"""Just enough Turkish morphology to build the dictionary: past tense and word recognition."""

import re

VOWELS = "aeıioöuüâîû"
_HARMONY = dict(zip("aıeiouöüâîû", "ııiiuuüüıiu"))
_FOLD = str.maketrans("âîû", "aiu")


def lower(text):
    """Lowercase with Turkish dotted and dotless i."""
    return text.replace("İ", "i").replace("I", "ı").lower()


def fold(text):
    """Key under which spelling variants meet: 'Şikâyet' and 'şikayet' are one word."""
    folded = lower(text).translate(_FOLD).replace("’", "'").replace("hükumet", "hükümet")
    return " ".join(folded.split())


#: Words the circumflex tells apart from another word: hâlâ (still), hala (aunt).
_DISTINCT = {"hâlâ", "hâl", "kâr", "âdet", "âlem", "âşık", "yâr", "hâkim", "dâhi", "âmâ", "kâbil", "hâmi"}


def spellings(text):
    """The text, and the text without circumflexes where that is only another spelling."""
    if any(word in _DISTINCT for word in lower(text).split()):
        return [text]
    plain = text.translate(str.maketrans("âîûÂÎÛ", "aiuAİU"))
    return [text] if plain == text else [text, plain]


def is_infinitive(text):
    return len(text) > 4 and text.endswith(("mek", "mak"))


def past_tense(infinitive):
    """'görmek' -> 'gördü', 'yardım etmek' -> 'yardım etti'; None when it is no infinitive."""
    if not is_infinitive(infinitive):
        return None
    stem = infinitive[:-3]
    vowel = next((letter for letter in reversed(stem) if letter in _HARMONY), None)
    if vowel is None or not stem[-1].isalpha():
        return None
    return stem + ("t" if stem[-1] in "fstkçşhp" else "d") + _HARMONY[vowel]


# Endings, loosely: enough to tell "yazı|yor" from "yaz|ıyor", not a full grammar.
_I, _A = "[ıiuü]", "[ae]"
_COPULA = (
    rf"(?:y?[dt]{_I}(?:m|n|k|n{_I}z|l{_A}r)?|y?m{_I}ş{_I}?\w*|y?s{_A}\w{{0,4}}|[dt]{_I}r(?:l{_A}r)?"
    rf"|y?{_I}m|y?{_I}z|s{_I}n(?:{_I}z)?)?"
)
NOMINAL_ENDING = re.compile(
    rf"(?:l{_A}r)?(?:{_I}?m{_I}z|{_I}?n{_I}z|{_I}?m|{_I}?n|s?{_I}|l{_A}r{_I})?"
    rf"(?:n?{_I}n|[yn]?{_I}|[yn]?{_A}|n?[dt]{_A}n?|y?l{_A}|[cç]{_A})?"
    rf"(?:ki(?:l{_A}r)?(?:n?{_I}n?|n?[dt]{_A}n?|n?{_A})?)?{_COPULA}"
)
VERBAL_ENDING = re.compile(
    rf"(?:{_I}?[ln]|t|[dt]{_I}r|{_I}ş)?(?:y?{_A}(?:bil|m))?(?:"
    rf"|m{_A}\w*|m{_I}yor\w*|m{_I}ş\w*|{_I}?yor\w*|[dt]{_I}(?:m|n|k|n{_I}z|l{_A}r|yd{_I}\w*|ys{_A}\w*)?"
    rf"|[dt]{_I}[ğk]\w*|y?{_A}c{_A}[ğk]\w*|(?:{_I}|{_A})?r(?:{_I}m|s{_I}n\w*|{_I}z|l{_A}r|ken|s{_A}\w*|d{_I}\w*|m{_I}ş\w*)?"
    rf"|s{_A}(?:m|n|k|n{_I}z|l{_A}r|yd{_I}\w*)?|s{_I}n(?:l{_A}r)?|y?{_I}n(?:{_I}z)?|y?{_A}l{_I}m|y?{_A}y{_I}m"
    rf"|y?{_I}p|y?{_A}r{_A}k|y?{_I}nc{_A}|y?{_A}n(?:\w*)|y?{_I}ş\w*|y?{_A}(?:s{_I}n?)?)"
)


#: Only these verbs turn a final t into d: gider, affeder, but atar, öğretir.
_SOFTENED = re.compile(
    r"(?:et|git|tat|güt|dit|(?:add|aff|azl|bahs|bahş|cezb|def|devr|emr|fark|feth|hacz|hall|hamd|haps|hazm|hicv"
    r"|his?s|hükm|kast|katl|kayb|kayd|keşf|küfr|lağv|lütf|mahv|men|meth|meyl|nakl|nakş|neşr|rapt|redd|resm|sabr"
    r"|sarf|sevk|seyr|şükr|tab|terk|vad|zann|zapt|zikr)et)"
)


def verb_stems(infinitive):
    """Shapes a verb's stem takes before endings: git-/gid-, başla-/başlı(yor)."""
    stem = infinitive[:-3]
    shapes = [stem]
    if _SOFTENED.fullmatch(stem):
        shapes.append(stem[:-1] + "d")
    if stem[-1] in "ae":
        shapes += [stem[:-1] + vowel for vowel in "ıiuü"]
    return shapes


def nominal_stems(word):
    """Shapes a noun's or adjective's stem takes: kitap/kitab-, renk/reng-, burun/burn-."""
    shapes = [word]
    if len(word) > 2 and word[-1] in "pçtk":
        shapes.append(word[:-1] + {"p": "b", "ç": "c", "t": "d", "k": "ğ"}[word[-1]])
        if word.endswith("nk"):
            shapes.append(word[:-1] + "g")
    if (
        4 <= len(word) <= 6
        and word[-1] not in VOWELS
        and word[-2] in "ıiuü"
        and word[-3] not in VOWELS
        and word[-4] in VOWELS
    ):
        shapes.append(word[:-2] + word[-1])
    return shapes


#: "e-posta" and "web sitesi" are both two tokens in a sentence.
_WORD_GAP = re.compile(r"[\s-]+")


class Lexicon:
    """Finds the dictionary forms a Turkish sentence contains."""

    def __init__(self, words):
        self._verbs = {}
        self._nominals = {}
        self._phrases = {}
        for word in words:
            self.add(word)

    def add(self, word):
        key = fold(word)
        *leading, last = _WORD_GAP.split(key)
        if not last:
            return
        table = self._phrases.setdefault(tuple(leading), ({}, {})) if leading else None
        verbs, nominals = table if table else (self._verbs, self._nominals)
        if is_infinitive(last):
            for stem in verb_stems(last):
                verbs.setdefault(stem, set()).add(key)
        else:
            for stem in nominal_stems(last):
                nominals.setdefault(stem, set()).add(key)

    @staticmethod
    def _match(token, verbs, nominals):
        found = set()
        nominal_found = False
        for end in range(len(token), 0, -1):
            stem, ending = token[:end], token[end:]
            if stem in verbs and VERBAL_ENDING.fullmatch(ending):
                # A narrowed stem ("başlı") only occurs before -yor.
                found |= {
                    word for word in verbs[stem]
                    if _WORD_GAP.split(word)[-1][:-3] == stem or stem[-1] == "d" or ending.startswith("yor")
                }
            if not nominal_found and stem in nominals and NOMINAL_ENDING.fullmatch(ending):
                found |= nominals[stem]
                nominal_found = True
        return found

    def analyze_token(self, token):
        return self._match(token, self._verbs, self._nominals)

    def analyze(self, tokens, cache=None):
        """Dictionary forms of the tokens and of the phrases they build."""
        found = set()
        for index, token in enumerate(tokens):
            if cache is None:
                found |= self.analyze_token(token)
            else:
                if token not in cache:
                    cache[token] = self.analyze_token(token)
                found |= cache[token]
            for length in (1, 2, 3):
                if index < length:
                    break
                table = self._phrases.get(tuple(tokens[index - length:index]))
                if table:
                    found |= self._match(token, *table)
        return found


_TOKEN = re.compile(r"[^\W\d_]+(?:'[^\W\d_]+)?")


def words(sentence):
    """Lowercase words without the endings an apostrophe sets off: Tom'un -> tom."""
    return [token.split("'")[0] for token in _TOKEN.findall(lower(sentence).replace("’", "'"))]


def tokenize(sentence):
    return words(fold(sentence))
