"""English text rules: the key a word is looked up by, and regular inflection.

The apps follow the same rules (Swift: ``Lemmatizer``, JavaScript: ``backend.js``); all three run
the cases in Packages/HighlightCore/Tests/HighlightCoreTests/Fixtures/lookup-cases.json. The builder
writes a row for every form the suffix rules would miss or get wrong, so the apps need no list of
irregular words.
"""

import re
import unicodedata

_FOOTNOTE_MARKS = re.compile("[\u00b9\u00b2\u00b3\u2070-\u2079]+")
_INVISIBLE = re.compile("[\u00ad\u200b-\u200d\u2060\ufeff]+")
_DOUBLED = re.compile(r"([b-df-hj-np-tv-z])\1$")


def normalize(text, line_break_hyphen=""):
    """One case, one kind of apostrophe, hyphen and space, and no punctuation around the text."""
    text = _INVISIBLE.sub("", _FOOTNOTE_MARKS.sub("", "" if text is None else str(text)))
    text = unicodedata.normalize("NFKC", text)
    text = re.sub("[\u2018\u2019\u02bc\u0060\u00b4]", "'", text)
    text = re.sub("[\u2010-\u2013]", "-", text)
    text = re.sub("[\u2014\u2015]", " ", text)
    text = re.sub(r"-[^\S\n]*\n\s*", line_break_hyphen, text)
    text = re.sub(r"\s+", " ", text)
    return re.sub(r"^[\W_]+|[\W_]+$", "", text).lower()


def suffix_bases(word):
    """Words `word` may be an inflection of, most likely first: 'studies' -> ['study', 'studie']."""

    def stem(suffix):
        return word[: -len(suffix)] if word.endswith(suffix) and len(word) > len(suffix) + 1 else None

    def with_e(base):
        doubled = [base[:-1]] if _DOUBLED.search(base) else []
        return [base, base + "e", *doubled]

    if base := stem("'s"):
        return [base]
    if base := stem("ies"):
        return [base + "y", base + "ie"]
    if base := stem("ied"):
        return [base + "y", base + "ie"]
    if base := stem("es"):
        return [base + "e", base]
    if not word.endswith("ss") and (base := stem("s")):
        return [base]
    if base := stem("ing"):
        return with_e(base)
    if base := stem("ed"):
        return with_e(base)
    if base := stem("iest"):
        return [base + "y"]
    if base := stem("ier"):
        return [base + "y"]
    if base := stem("est"):
        return with_e(base)
    if base := stem("er"):
        return with_e(base)
    if base := stem("ily"):
        return [base + "y"]
    if base := stem("ly"):
        return [base, base + "le"]
    return []
