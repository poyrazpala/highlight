#!/usr/bin/env python3
"""Build the offline English-Turkish dictionary (SQLite).

    tools/fetch_sources.sh            # once: downloads the open sources to build/sources
    python3 tools/build_dict.py       # writes Resources/en_tr.sqlite

The table matches HighlightCore's ``SQLiteDictionaryStore``:

    entries(id, headword, normalized, pos, ipa, meanings_json, examples_json, freq_rank)

``normalized`` is the text a reader paints. ``headword`` is the dictionary word it belongs to, so an
inflected form has a row of its own ("saw": see, "gördü") beside the word that merely looks the same
("saw": saw, "testere"). Rows of one ``normalized`` are stored in the order to display them.

Translations come from Wiktionary (CC BY-SA) and from curated_en_tr.txt; which meaning comes first
is measured on Tatoeba sentence pairs (CC BY). Only the standard library is used.
"""

import argparse
import json
import re
import sqlite3
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from pathlib import Path

import turkish as tr
from corpus import Corpus, tatoeba_pairs
from english import normalize, suffix_bases
from wiktionary import (
    POS_ALIASES, english_rows, records, turkish_glosses, turkish_wiktionary, turkish_words,
)

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
DEFAULT_FREQ_RANK = 999_999

SCHEMA = """
CREATE TABLE entries (
    id INTEGER PRIMARY KEY,
    headword TEXT NOT NULL,
    normalized TEXT NOT NULL,
    pos TEXT NOT NULL,
    ipa TEXT,
    meanings_json TEXT NOT NULL,
    examples_json TEXT,
    freq_rank INTEGER DEFAULT 999999
);
CREATE INDEX idx_entries_normalized ON entries(normalized);
"""

#: A card with more meanings than this is hard to read.
MAX_MEANINGS = 8
#: How many sentences the sources' own ranking is worth against the corpus.
PRIOR_SENTENCES = 20
#: Below this many sentences the corpus is no evidence against a translation.
ENOUGH_SENTENCES = 20
#: Old spellings are kept of words that occur in at least this many sentences.
COMMON_WORD_SENTENCES = 50

#: Forms of each part of speech that count as uses of the word.
FORM_TAGS = {
    "verb": {"past", "participle", "third-person"},
    "noun": {"plural"},
    "adj": {"comparative", "superlative"},
    "adv": {"comparative", "superlative"},
}

#: Crude words, which are dropped wherever a word has another translation.
VULGAR = re.compile(
    r"\b(?:sik(?:mek|iş\w*|tir\w*|ik|im)?|am(?:cık|ına)\w*|yarr?ak|göt(?:veren|ü)?|orospu\w*|piç|taşak\w*"
    r"|kahpe|ibne|gavat|kaltak|dalyarak|bok(?: gibi)?|osbir)\b"
)


def clean_headword(value):
    return re.sub(r"\s+", " ", "" if value is None else str(value)).strip()


def unique_strings(values):
    result = []
    for value in values or []:
        text = "" if value is None else str(value).strip()
        if text and text not in result:
            result.append(text)
    return result


def split_meanings(text):
    """Split at commas, but not at those inside parentheses."""
    return [piece.strip() for piece in re.split(r",(?![^()]*\))", text) if piece.strip()]


# --- Candidates --------------------------------------------------------------------


@dataclass
class Candidate:
    text: str
    order: int
    weight: float = 0.0
    sources: set = field(default_factory=set)
    spellings: list = field(default_factory=list)
    #: False for a word that is never this part of speech: "ağaç" for the verb "tree".
    fits: bool = True


@dataclass
class Group:
    """Translations of one word as one part of speech (and one etymology, where those differ)."""

    headword: str
    pos: str
    ipa: str | None = None
    prominence: int = 0
    forms: list = field(default_factory=list)
    current: bool = True
    irregular: frozenset = frozenset()
    candidates: dict = field(default_factory=dict)
    examples: list = field(default_factory=list)
    #: False when none of the translations can be this part of speech.
    fits: bool = True
    #: Set for curated entries that must be shown exactly as written.
    fixed: list | None = None
    fixed_order: int = 0

    def add(self, text, weight, source, fits=True):
        key = tr.fold(text)
        candidate = self.candidates.setdefault(key, Candidate(text, len(self.candidates), fits=fits))
        candidate.weight += weight
        candidate.sources.add(source)
        if source == "curated":
            candidate.text = text
        elif text not in candidate.spellings:
            candidate.spellings.append(text)

    def surfaces(self, word):
        wanted = FORM_TAGS.get(self.pos, set())
        return [word, *(form.lower() for form, tags in self.forms if tags & wanted)]


@dataclass
class Entry:
    headword: str
    normalized: str
    pos: str
    ipa: str | None
    meanings: list
    examples: list = field(default_factory=list)
    freq_rank: int = DEFAULT_FREQ_RANK


@dataclass
class Sources:
    """Paths of the downloaded sources; any may be missing."""

    seeds: list = field(default_factory=list)
    curated: Path | None = None
    english: Path | None = None
    turkish: Path | None = None
    turkish_wiktionary: Path | None = None
    sentences: tuple | None = None

    @classmethod
    def in_directory(cls, directory):
        def path(name):
            return directory / name if (directory / name).exists() else None

        sentences = tuple(path(f"tatoeba-{name}.tsv.bz2") for name in ("en", "tr", "links"))
        return cls(
            seeds=[TOOLS / "seed_en_tr.jsonl"],
            curated=TOOLS / "curated_en_tr.txt",
            english=path("kaikki-en.jsonl.gz"),
            turkish=path("kaikki-tr.jsonl"),
            turkish_wiktionary=path("trwiktionary.jsonl.gz"),
            sentences=sentences if all(sentences) else None,
        )


class DictionaryBuilder:
    def __init__(self, sources, log=lambda message: None):
        self.sources = sources
        self.log = log
        self.groups = defaultdict(list)
        self.definitions = defaultdict(list)
        self.form_ipa = {}
        self.hidden = set()
        self.curated_forms = defaultdict(list)
        self.turkish_kinds = {}
        self.old_turkish = set()
        self.variants = {}
        self.seed_ranks = {}
        self.corpus = None

    # Reading

    def read(self):
        self.turkish_kinds, self.old_turkish = turkish_words(
            path for path in (self.sources.turkish, self.sources.turkish_wiktionary) if path
        )
        inverted = []
        if self.sources.turkish:
            for word, pos, terms, plain in turkish_glosses(self.sources.turkish):
                inverted.append((word, pos, terms, 2.0 if plain else 0.7, "gloss"))
            self.log(f"Turkish entries of the English Wiktionary: {len(inverted)}")
        if self.sources.turkish_wiktionary:
            for kind, word, pos, *rest in turkish_wiktionary(self.sources.turkish_wiktionary):
                if kind == "tr":
                    inverted.append((word, pos, rest[0], 2.0, "turkish"))
                else:
                    self.definitions[normalize(word)].append((word, pos, rest[0], rest[1]))
            self.log(f"English entries of the Turkish Wiktionary: {len(self.definitions)}")

        wanted = {normalize(term) for _, _, terms, _, _ in inverted for term in terms}
        curated = list(curated_entries(self.sources.curated)) if self.sources.curated else []
        wanted |= {word for word, *_ in curated} | set(self.definitions)
        seeds = [record for path in self.sources.seeds for record in records(path)]
        wanted |= {normalize(record.get("headword") or record.get("word")) for record in seeds}

        if self.sources.english:
            count = 0
            for row in english_rows(self.sources.english):
                normalized = normalize(row.word)
                if row.is_form:
                    if row.ipa:
                        self.form_ipa.setdefault((normalized, row.pos), row.ipa)
                elif row.variant_of and not row.turkish:
                    self.add_variant(normalized, row)
                elif normalized and (row.turkish or normalized in wanted):
                    self.add_row(normalized, row)
                    count += 1
            self.log(f"English entries of the English Wiktionary: {count}")

        for word, pos, terms, weight, source in inverted:
            for term in dict.fromkeys(terms):
                self.add_translation(term, pos, word, weight, source)
        for record in seeds:
            self.add_seed(record)
        for order, entry in enumerate(curated):
            self.add_curated(order, *entry)

    def add_row(self, normalized, row):
        irregular = frozenset(
            form for form, tags in row.forms if "past" in tags and not form.endswith("ed")
        )
        group = next(
            (
                group for group in self.groups[normalized]
                if group.pos == row.pos and group.headword == row.word and group.irregular == irregular
                and (group.ipa == row.ipa or not group.ipa or not row.ipa)
            ),
            None,
        )
        if group is None:
            group = Group(row.word, row.pos, row.ipa, irregular=irregular, current=False)
            self.groups[normalized].append(group)
        group.ipa = group.ipa or row.ipa
        group.prominence += row.prominence
        group.current = group.current or row.current
        group.forms += [form for form in row.forms if form not in group.forms]
        for position, translation in enumerate(row.turkish):
            text, fits = self.fitting(translation, row.pos)
            group.add(text, max(1.5, 3 - 0.15 * position), "editor", fits)

    def add_variant(self, normalized, row):
        """Remember "honour" as another way to write "honor"; used if nothing else is known about it."""
        target = normalize(row.variant_of)
        if (
            len(normalized) > 2 and normalized.isascii() and row.pos != "name" and target != normalized
            # The apps look up "tea-kettle" as "teakettle" and "tea kettle" themselves.
            and target not in (normalized.replace("-", ""), normalized.replace("-", " "))
        ):
            self.variants.setdefault(normalized, (target, row.current))

    def fitting(self, text, pos):
        """The text in the shape its part of speech asks for, and whether it can be that at all.

        The sources give 'denemek' for the noun "try" and 'cevaplama' for the verb "reply".
        """
        *_, last = text.split()
        word_kinds = self.turkish_kinds.get(tr.fold(last), set())
        infinitive = tr.is_infinitive(last) and (not word_kinds or "verb" in word_kinds)
        if pos == "verb":
            if tr.is_infinitive(last):
                return text, True
            if last.endswith(("ma", "me")) and "verb" in self.turkish_kinds.get(tr.fold(last) + "k", ()):
                return text + "k", True
            return text, "-" in text
        if pos == "noun" and infinitive and word_kinds == {"verb"}:
            return text[:-1], True
        kinds = self.turkish_kinds.get(tr.fold(text))
        if pos == "noun" and kinds:
            return text, bool(kinds & {"noun", "name", "num", "pron", "verb"})
        if pos == "adj":
            return text, not infinitive and (not kinds or bool(kinds & {"adj", "num", "det", "pron", "verb"}))
        return text, True

    def add_translation(self, term, pos, text, weight, source):
        """Attach a translation to the word's main entry; ignored when the word has no such entry."""
        groups = [group for group in self.groups.get(normalize(term), ()) if group.current]
        if term[:1].isupper():
            # "March" is the month, whatever part of speech the Turkish side gives it.
            groups = [
                group for group in groups
                if group.headword == term and (group.pos == pos or {group.pos, pos} == {"name", "noun"})
            ]
        else:
            groups = [group for group in groups if group.pos == pos and not group.headword[:1].isupper()]
        if not groups:
            return
        text, fits = self.fitting(text, pos)
        key = tr.fold(text)
        group = next((group for group in groups if key in group.candidates), None)
        group = group or max(groups, key=lambda group: group.prominence)
        group.add(text, weight, source, fits)

    def main_group(self, normalized, headword, pos):
        groups = [
            group for group in self.groups[normalized]
            # Sources disagree on what to call an expression: phrase, verb, preposition …
            if group.pos == pos or " " in normalized
        ]
        if groups:
            return max(groups, key=lambda group: (group.headword == headword, group.current, group.prominence))
        ipa = next((group.ipa for group in self.groups[normalized] if group.ipa), None)
        group = Group(headword, pos, ipa)
        self.groups[normalized].append(group)
        return group

    def add_seed(self, record):
        headword = clean_headword(record.get("headword") or record.get("word"))
        normalized = normalize(headword)
        meanings = unique_strings(record.get("meanings"))
        if not normalized or not meanings:
            return
        pos = clean_headword(record.get("pos")) or "unknown"
        group = self.main_group(normalized, headword, POS_ALIASES.get(pos, pos))
        group.ipa = group.ipa or (record.get("ipa") or "").strip() or None
        group.examples = unique_strings([*group.examples, *(record.get("examples") or [])])
        for position, meaning in enumerate(meanings):
            group.add(meaning, 6 - 0.2 * position, "curated")
        try:
            self.seed_ranks[normalized] = int(record.get("freq_rank"))
        except (TypeError, ValueError):
            pass

    def add_curated(self, order, normalized, base, pos, mode, meanings):
        if mode == "-":
            self.hidden |= {(normalized, pos, tr.fold(meaning)) for meaning in meanings}
            return
        if base:
            self.curated_forms[normalized].append((base, pos, meanings, order))
            return
        group = self.main_group(normalized, normalized, pos)
        if mode == "!":
            group.fixed, group.fixed_order = meanings, order
            # The curated entry stands for every etymology of this part of speech.
            self.groups[normalized] = [
                other for other in self.groups[normalized]
                if other is group or (other.pos != pos and " " not in normalized)
            ]
            group.pos = pos
        else:
            for position, meaning in enumerate(meanings):
                group.add(meaning, 6 - 0.2 * position, "curated")

    # Composing

    def measure(self):
        if not self.sources.sentences:
            return
        words = {
            candidate.text
            for groups in self.groups.values() for group in groups for candidate in group.candidates.values()
        }
        self.corpus = Corpus(tatoeba_pairs(*self.sources.sentences), tr.Lexicon(words))
        self.log(f"Turkish words looked for in the sentences: {len(words)}")

    def share(self, surfaces, meaning):
        return self.corpus.share(surfaces, meaning) if self.corpus else 0.0

    def sentence_count(self, surfaces):
        return self.corpus.translations(surfaces)[0] if self.corpus else 0

    def rank(self, normalized, group):
        """The group's meanings, best first, without those the sentences speak against."""
        if group.fixed is not None:
            return group.fixed
        if (normalized, group.pos, "*") in self.hidden:
            return []
        candidates = [
            candidate for key, candidate in group.candidates.items()
            if (normalized, group.pos, key) not in self.hidden
        ]
        group.fits = any(candidate.fits for candidate in candidates)
        candidates = [candidate for candidate in candidates if candidate.fits or not group.fits]
        surfaces = group.surfaces(normalized)
        total = self.sentence_count(surfaces)
        shares = {id(candidate): self.share(surfaces, candidate.text) for candidate in candidates}
        for candidate in candidates:
            if tr.fold(candidate.text) in self.old_turkish:
                candidate.weight *= 0.3
        votes = sum(candidate.weight for candidate in candidates) or 1

        def score(candidate):
            expected = PRIOR_SENTENCES * candidate.weight / votes
            return (shares[id(candidate)] * total + expected) / (total + PRIOR_SENTENCES)

        kept = []
        for candidate in sorted(candidates, key=lambda candidate: (-score(candidate), candidate.order)):
            share = shares[id(candidate)]
            attested = not self.corpus or self.corpus.frequency(candidate.text) > 0
            editor = "editor" in candidate.sources
            if "curated" in candidate.sources:
                good = True
            elif total >= ENOUGH_SENTENCES:
                good = share >= 0.01 or attested and (
                    (editor and candidate.order < 5) or (candidate.weight >= 4 and share > 0)
                )
            else:
                good = (attested and candidate.weight >= 2) or (editor and (candidate.order < 3 or not kept))
            # Nothing better is known about a rare word.
            if good or (not kept and total < ENOUGH_SENTENCES):
                kept.append(self.best_spelling(candidate))
        return kept[:MAX_MEANINGS]

    def best_spelling(self, candidate):
        """'adil' rather than 'âdil', by what the sentences use; curated spellings stay."""
        if not self.corpus or "curated" in candidate.sources:
            return candidate.text
        variants = [text for spelling in candidate.spellings for text in tr.spellings(spelling)]
        return self.corpus.spelling(list(dict.fromkeys(variants)))

    def compose(self):
        """Entries in display order, grouped by the text they are looked up by."""
        own = {}
        for normalized, groups in self.groups.items():
            kept = [(group, meanings) for group in groups if (meanings := self.rank(normalized, group))]
            if any(group.fits for group, _ in kept):
                kept = [(group, meanings) for group, meanings in kept if group.fits]
            if any(not VULGAR.search(tr.fold(meaning)) for _, meanings in kept for meaning in meanings):
                kept = [
                    (group, clean) for group, meanings in kept
                    if (clean := [m for m in meanings if not VULGAR.search(tr.fold(m))])
                ]
            if kept:
                own[normalized] = kept
        for normalized, definitions in self.definitions.items():
            definitions = [row for row in definitions if (normalized, row[1], "*") not in self.hidden]
            if normalized not in own and (kept := list(definition_groups(definitions))):
                own[normalized] = kept

        variants = {
            normalized: own[target] for normalized, (target, current) in self.variants.items()
            if normalized not in own and target in own
            # Old spellings only of common words: "shew", "publick".
            and (current or self.sentence_count([target]) >= COMMON_WORD_SENTENCES)
        }
        derived = self.derive(own, own.keys() | variants.keys())
        for normalized, kept in variants.items():
            if normalized not in derived:
                own[normalized] = kept
        entries = []
        for normalized in own.keys() | derived.keys() | self.curated_forms.keys():
            if normalized:
                entries += self.arrange(normalized, own.get(normalized, []), derived.get(normalized, []))
        ranks = self.frequency_ranks({entry.normalized for entry in entries})
        for entry in entries:
            entry.freq_rank = ranks.get(entry.normalized, DEFAULT_FREQ_RANK)
        position = {id(entry): index for index, entry in enumerate(entries)}
        entries.sort(key=lambda entry: (entry.freq_rank, entry.normalized, position[id(entry)]))
        return entries

    def derive(self, own, known):
        """Rows for inflected forms the suffix rules would miss, mistake or hide.

        {form: [(group, meanings, is a simple past)]}
        """
        bases = defaultdict(list)
        for normalized, kept in own.items():
            if " " in normalized:
                continue
            for group, meanings in kept:
                wanted = FORM_TAGS.get(group.pos, set())
                forms = {}
                for form, tags in group.forms:
                    if tags & wanted:
                        key = normalize(form)
                        forms[key] = forms.get(key, False) or ("past" in tags and "participle" not in tags)
                for form, past in forms.items():
                    if form and form != normalized and " " not in form and ("'" in form) <= ("'" in normalized):
                        bases[form].append((normalized, group, meanings, past))

        derived = {}
        for form, readings in bases.items():
            by_rule = next((base for base in suffix_bases(form) if base in known), None)
            if form in own or any(base != by_rule for base, *_ in readings):
                derived[form] = [
                    (group, meanings, past and base not in suffix_bases(form))
                    for base, group, meanings, past in readings
                ]
        return derived

    def arrange(self, normalized, own, derived):
        """One word's entries, the likeliest reading first and proper names last."""
        fixed, scored = [], []
        curated_bases = set()
        for base, pos, meanings, order in self.curated_forms.get(normalized, []):
            curated_bases |= {(base, part) for part in (pos, *(("adj", "adv") if pos in ("adj", "adv") else ()))}
            ipa = self.form_ipa.get((normalized, pos))
            fixed.append((order, Entry(base, normalized, pos, ipa, meanings)))
        total = self.sentence_count([normalized])
        prominence = sum(group.prominence for group, _ in own) + sum(group.prominence for group, *_ in derived) or 1

        def score(group, meanings):
            share = min(1.0, sum(self.share([normalized], meaning) for meaning in meanings[:4]))
            prior = PRIOR_SENTENCES * group.prominence / prominence
            return (group.pos != "name", (share * total + prior) / (total + PRIOR_SENTENCES))

        for group, meanings in own:
            entry = Entry(group.headword, normalized, group.pos, group.ipa, meanings, group.examples)
            if group.fixed is not None:
                fixed.append((group.fixed_order, entry))
            else:
                scored.append((score(group, meanings), entry))
        for group, meanings, past in derived:
            base = normalize(group.headword)
            if (base, group.pos) in curated_bases or (group.fixed is not None and (fixed or curated_bases)):
                continue
            if (normalized, group.pos, "*") in self.hidden:
                continue
            shown = meanings
            if past:
                shown = unique_strings(filter(None, map(tr.past_tense, meanings))) or meanings
            # Never the base word's own pronunciation: "saw" does not sound like "see".
            ipa = self.form_ipa.get((normalized, group.pos))
            scored.append((score(group, meanings), Entry(group.headword, normalized, group.pos, ipa, shown)))
        fixed.sort(key=lambda item: item[0])
        scored.sort(key=lambda item: item[0], reverse=True)
        return merge_entries([entry for _, entry in fixed], [entry for _, entry in scored])

    def frequency_ranks(self, words):
        if not self.corpus:
            return self.seed_ranks
        counts = Counter({word: self.corpus.occurrences(word) for word in words})
        ranks, previous, rank = {}, None, 0
        for position, (word, count) in enumerate(counts.most_common(), start=1):
            if not count:
                break
            if count != previous:
                rank, previous = position, count
            ranks[word] = rank
        return ranks


def merge_entries(fixed, scored):
    """One list without entries that would look the same on the card or only repeat another."""
    merged = []
    for entry in [*fixed, *scored]:
        twin = next(
            (
                other for other in merged
                if (other.headword, other.pos) == (entry.headword, entry.pos)
                and (other.ipa == entry.ipa or not other.ipa or not entry.ipa)
            ),
            None,
        )
        if twin is None:
            shown = {tr.fold(m) for other in merged if other.headword == entry.headword for m in other.meanings}
            if entry in fixed or not shown.issuperset(map(tr.fold, entry.meanings)):
                merged.append(entry)
            continue
        twin.ipa = twin.ipa or entry.ipa
        known = {tr.fold(meaning) for meaning in twin.meanings}
        twin.meanings = (twin.meanings + [m for m in entry.meanings if tr.fold(m) not in known])[:MAX_MEANINGS]
        twin.examples = unique_strings([*twin.examples, *entry.examples])
    return merged


def definition_groups(definitions):
    """Turkish definitions, for words no other source translates."""
    for word, pos, glosses, ipa in definitions:
        meanings = []
        for gloss in glosses:
            pieces = [piece.strip(" .") for piece in re.split(r"[,;]", gloss)]
            short = len(pieces) > 1 and all(len(piece.split()) <= 3 for piece in pieces) and "(" not in gloss
            meanings += pieces if short else [gloss.strip().rstrip(".")]
        meanings = [
            meaning for meaning in unique_strings(meanings)
            if 1 < len(meaning) <= 120 and not re.search(r"[{}\[\]<>|=*]", meaning)
        ]
        if meanings:
            yield Group(word, pos, ipa), meanings[:MAX_MEANINGS]


def curated_entries(path):
    """(normalized, base or None, pos, mode, meanings) for each line of curated_en_tr.txt."""
    for number, line in enumerate(Path(path).read_text(encoding="utf-8").splitlines(), start=1):
        if not line.strip() or line.startswith("#"):
            continue
        fields = [part.strip() for part in line.split("|")]
        if len(fields) != 3 or not all(fields):
            raise ValueError(f"{path}:{number}: expected 'word | pos | meanings'")
        word, _, base = (part.strip() for part in fields[0].partition("<"))
        pos, mode = re.fullmatch(r"(\w+)([!-]?)", fields[1]).groups()
        yield normalize(word), base or None, pos, mode, split_meanings(fields[2])


# --- Output ------------------------------------------------------------------------


def write_database(entries, output_path):
    """Write the database next to its destination, then move it into place."""
    output_path = Path(output_path)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    temporary = output_path.with_name(output_path.name + ".tmp")
    temporary.unlink(missing_ok=True)
    try:
        connection = sqlite3.connect(temporary)
        try:
            connection.executescript(SCHEMA)
            with connection:
                connection.executemany(
                    "INSERT INTO entries VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                    (
                        (
                            number, entry.headword, entry.normalized, entry.pos, entry.ipa,
                            encode_strings(entry.meanings),
                            encode_strings(entry.examples) if entry.examples else None,
                            entry.freq_rank,
                        )
                        for number, entry in enumerate(entries, start=1)
                    ),
                )
            connection.execute("VACUUM")
        finally:
            connection.close()
        temporary.replace(output_path)
    finally:
        temporary.unlink(missing_ok=True)
        temporary.with_name(temporary.name + "-journal").unlink(missing_ok=True)


def encode_strings(values):
    return json.dumps(values, ensure_ascii=False, separators=(",", ":"))


def build_database(sources, output_path, log=lambda message: None):
    """Build the database and return the number of entries."""
    builder = DictionaryBuilder(sources, log)
    builder.read()
    builder.measure()
    entries = builder.compose()
    write_database(entries, output_path)
    return len(entries)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--sources", type=Path, default=ROOT / "build" / "sources", metavar="DIR")
    parser.add_argument("--output", type=Path, default=ROOT / "Resources" / "en_tr.sqlite", metavar="SQLITE")
    arguments = parser.parse_args(argv)
    sources = Sources.in_directory(arguments.sources)
    missing = [
        name for name in ("english", "turkish", "turkish_wiktionary", "sentences") if not getattr(sources, name)
    ]
    if missing:
        parser.error(f"missing in {arguments.sources}: {', '.join(missing)}. Run tools/fetch_sources.sh first.")
    count = build_database(sources, arguments.output, log=print)
    print(f"Wrote {count} entries to {arguments.output} ({arguments.output.stat().st_size} bytes).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
