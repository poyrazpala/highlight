"""Readers for the Wiktionary extracts published by kaikki.org."""

import gzip
import json
import re
from dataclasses import dataclass, field
from pathlib import Path

from turkish import fold

# Kaikki writes some parts of speech in more than one way.
POS_ALIASES = {
    "adjective": "adj", "adverb": "adv", "preposition": "prep", "postp": "prep",
    "conjunction": "conj", "article": "det", "contraction": "phrase", "prep_phrase": "phrase",
    "adv_phrase": "phrase", "interj": "intj",
}
# Affixes and characters are not words a reader can paint.
SKIPPED_POS = {
    "prefix", "suffix", "infix", "interfix", "circumfix", "affix", "combining_form",
    "character", "punct", "punctuation", "symbol", "abbrev", "root",
}
OLD_TAGS = {
    "archaic", "obsolete", "dated", "historical", "rare", "uncommon", "dialectal", "regional",
    "nonstandard", "proscribed", "poetic", "Ottoman-Turkish", "misspelling",
}
# Tags of forms nobody meets in ordinary text.
ODD_FORM_TAGS = OLD_TAGS | {
    "pronunciation-spelling", "eye-dialect", "slang", "Internet", "humorous", "informal",
    "colloquial", "error-unknown-tag", "in-compounds",
}


@dataclass
class EnglishRow:
    """One part of speech under one etymology of an English word."""

    word: str
    pos: str
    ipa: str | None = None
    turkish: list = field(default_factory=list)
    #: Translations into any language: how central this row is to the word.
    prominence: int = 0
    #: [(form, tags)] for forms in ordinary use.
    forms: list = field(default_factory=list)
    #: False when every sense is archaic, obsolete and so on.
    current: bool = True
    #: True when the row only says "plural of …".
    is_form: bool = False
    #: The word this is only another spelling or a short form of: "honour" -> "honor".
    variant_of: str | None = None


def open_text(path):
    path = Path(path)
    return gzip.open(path, "rt", encoding="utf-8") if path.suffix == ".gz" else path.open(encoding="utf-8")


def records(path):
    with open_text(path) as handle:
        for number, line in enumerate(handle, start=1):
            if not line.strip():
                continue
            try:
                yield json.loads(line)
            except json.JSONDecodeError as error:
                raise ValueError(f"{path}:{number}: invalid JSON: {error}") from error


def part_of_speech(record):
    pos = record.get("pos") or ""
    return POS_ALIASES.get(pos, pos)


def clean_turkish(text):
    """Strip wiki leftovers from a translation; None when nothing usable remains."""
    text = re.sub(r"\{\{t[^|}]*\|(?:[^|}]*\|)*(?:\d=)?([^|}]*)\}\}", r"\1", text or "")
    text = re.sub(r"\[\[([^\[\]|]+)\]\]", r"\1", text)
    text = re.sub(r"\[[^\]]*\]", "", text)
    text = re.sub(r"\s+", " ", text).lstrip(" .;,:–=\u200b").rstrip(" .;,:-–=\u200b")
    if text.count("(") != text.count(")"):
        text = re.sub(r"\s*\([^)]*$", "", text).replace(")", "")
    if not text or re.search(r"[{}\[\]<>|=*#]", text) or not re.search(r"[^\W\d_]", text):
        return None
    return text


def _translations(record, language):
    for source in (record, *(record.get("senses") or [])):
        for translation in source.get("translations") or []:
            if (translation.get("lang_code") or translation.get("code")) == language:
                yield translation.get("word") or ""


def _tags(sense):
    return set(sense.get("tags") or [])


def _is_current(sense):
    # "recognise" is tagged nonstandard, being a "Non-Oxford British English standard spelling".
    return not _tags(sense) & OLD_TAGS or "standard spelling" in (sense.get("glosses") or [""])[-1]


_SPELLING_OF = re.compile(r"\b(?:spelling|form) of ([^\s.,;:(“][^.,;:(“]*)")


def _variant_of(senses):
    """What the first sense is a variant of, whether it is marked up as such or only says so."""
    if not senses or _tags(senses[0]) & {"misspelling", "initialism", "acronym", "form-of"}:
        return None
    if targets := senses[0].get("alt_of"):
        return targets[0].get("word")
    match = _SPELLING_OF.search((senses[0].get("glosses") or [""])[-1])
    return match[1].strip() if match else None


def english_rows(path):
    """Every English entry of the English Wiktionary."""
    for record in records(path):
        pos = part_of_speech(record)
        if record.get("lang_code", "en") != "en" or not record.get("word") or pos in SKIPPED_POS:
            continue
        senses = record.get("senses") or []
        turkish = []
        for translation in _translations(record, "tr"):
            for piece in re.split(r"[;,]", translation) if "(" not in translation else [translation]:
                piece = clean_turkish(piece)
                if piece and piece not in turkish:
                    turkish.append(piece)
        yield EnglishRow(
            word=record["word"],
            pos=pos,
            ipa=next((s["ipa"] for s in record.get("sounds") or [] if s.get("ipa")), None),
            turkish=turkish,
            prominence=sum(len(s.get("translations") or []) for s in (record, *senses)),
            forms=[
                (form["form"], frozenset(form.get("tags") or []))
                for form in record.get("forms") or []
                if form.get("form") and not form.get("source") and not ODD_FORM_TAGS & set(form.get("tags") or [])
            ],
            current=not senses or any(_is_current(sense) for sense in senses),
            is_form=bool(senses) and all(sense.get("form_of") for sense in senses),
            variant_of=_variant_of(senses),
        )


_PARENTHESES = re.compile(r"\([^()]*\)")
_ARTICLE = re.compile(r"^(?:a|an|the|to) (?=\S)")


def gloss_terms(gloss):
    """'(film) to direct; to manage, govern' -> ['direct', 'manage', 'govern'], True.

    The flag tells whether the gloss is a plain list of equivalents rather than a definition.
    """
    text = _PARENTHESES.sub("", gloss).strip().rstrip(".")
    pieces = [piece.strip() for piece in re.split(r"[,;/]| or ", text) if piece.strip()]
    terms = [_ARTICLE.sub("", piece.lower() if piece[:3].lower() == "to " else piece) for piece in pieces]
    return terms, len(pieces) <= 6 and all(len(term.split()) <= 3 for term in terms)


def turkish_words(paths):
    """The parts of speech of each Turkish word, and the words of which every sense is old."""
    kinds, current, old = {}, set(), set()
    for path in paths:
        for record in records(path):
            if record.get("lang_code") != "tr" or not record.get("word"):
                continue
            key = fold(record["word"])
            kinds.setdefault(key, set()).add(part_of_speech(record))
            for sense in record.get("senses") or []:
                (old if _tags(sense) & OLD_TAGS else current).add(key)
    return kinds, old - current


def turkish_glosses(path):
    """(Turkish word, pos, English terms, is a plain list) for each sense in current use."""
    for record in records(path):
        pos = part_of_speech(record)
        if record.get("lang_code") != "tr" or pos in SKIPPED_POS:
            continue
        for sense in record.get("senses") or []:
            if not sense.get("glosses") or sense.get("form_of") or sense.get("alt_of") or _tags(sense) & OLD_TAGS:
                continue
            terms, plain = gloss_terms(sense["glosses"][-1])
            if terms:
                yield record["word"], pos, terms, plain


def turkish_wiktionary(path):
    """Two kinds of entries of the Turkish Wiktionary.

    ("tr", Turkish word, pos, English translations) and ("en", English word, pos, Turkish glosses, ipa).
    """
    for record in records(path):
        pos = part_of_speech(record)
        language = record.get("lang_code")
        if language not in ("tr", "en") or not record.get("word") or pos in SKIPPED_POS:
            continue
        senses = record.get("senses") or []
        if language == "tr":
            terms = [term for word in _translations(record, "en") for term in gloss_terms(word)[0]]
            if terms:
                yield "tr", record["word"], pos, terms
        elif pos not in ("name",):
            glosses = [
                gloss
                for sense in senses
                if not _tags(sense) & {"form-of", "alt-of", "abbreviation", "no-gloss"} and not sense.get("form_of")
                for gloss in (sense.get("glosses") or [])[-1:]
                if not INFLECTION_NOTE.search(gloss) and fold(gloss) != fold(record["word"])
            ]
            ipa = next((s["ipa"] for s in record.get("sounds") or [] if s.get("ipa")), None)
            if glosses:
                yield "en", record["word"], pos, glosses, ipa


#: Glosses that name an inflection instead of translating: "çoğul çekimi: scholar".
INFLECTION_NOTE = re.compile(
    r"çekimi\s*:|(?:zaman|kişi|ad|fiil|çoğul|tekil) çekimi\.?$"
    r"|(?:fiilinin|eyleminin|kelimesinin|sözcüğünün|adının|isminin|sıfatının) .*"
    r"(?:kipi|hâli|hali|çekimi|biçimi|çoğulu|ortacı|ortaç|zamanı|şekli|derecesi|mastarı|şahsı)"
    r"|^Çoğul ad|çoğul hâli|çoğul hali|tekil şahıslar? için|tanımisteniyor|Türkçe çevirisi şimdilik"
    r"|\S yazım (?:şekli|hatası)|(?:geçmiş|geniş) zaman(?:ı|da)? (?:hâli|hali|kipi|ortacı)",
    re.IGNORECASE,
)
