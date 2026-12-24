"""How often a Turkish word translates an English one, measured on Tatoeba sentence pairs."""

import bz2
import re
from collections import Counter, defaultdict

from turkish import fold, lower, tokenize, words

_ENGLISH_TOKEN = re.compile(r"[a-z]+(?:'[a-z]+)?")


def english_tokens(sentence):
    tokens = _ENGLISH_TOKEN.findall(sentence.lower().replace("’", "'"))
    return [token[:-2] if token.endswith("'s") else token for token in tokens]


def tatoeba_pairs(english_path, turkish_path, links_path):
    """Yield (English, Turkish) sentences from Tatoeba's per-language exports."""

    def sentences(path):
        with bz2.open(path, "rt", encoding="utf-8") as handle:
            return {row[0]: row[2] for row in (line.rstrip("\n").split("\t") for line in handle) if len(row) > 2}

    english, turkish = sentences(english_path), sentences(turkish_path)
    with bz2.open(links_path, "rt", encoding="utf-8") as handle:
        for line in handle:
            first, second = line.split()[:2]
            if first in turkish and second in english:
                yield english[second], turkish[first]


class Corpus:
    """Co-occurrence of English words with Turkish dictionary forms."""

    #: Sentences looked at per English word; more would not change the ranking.
    SAMPLE = 2000

    def __init__(self, pairs, lexicon):
        self._sentences = defaultdict(list)
        self._turkish = []
        self._frequency = Counter()
        self._english = []
        self._spellings = Counter()
        self._cache = {}
        analyses = {}
        for english, turkish in pairs:
            index = len(self._turkish)
            found = frozenset(lexicon.analyze(tokenize(turkish), analyses))
            self._turkish.append(found)
            self._spellings.update(words(turkish))
            self._frequency.update(found)
            tokens = english_tokens(english)
            self._english.append(" ".join(tokens))
            for token in set(tokens):
                self._sentences[token].append(index)

    def _indices(self, forms):
        """Sentences containing any of the forms; a form may be a phrase."""
        found = set()
        for form in forms:
            words = english_tokens(form)
            if not words:
                continue
            rarest = min((self._sentences.get(word, []) for word in words), key=len)
            if len(words) == 1:
                found.update(rarest)
            else:
                phrase = f" {' '.join(words)} "
                found.update(i for i in rarest if phrase in f" {self._english[i]} ")
        return sorted(found)

    def translations(self, forms):
        """(number of sentences, Counter of the Turkish words in them) for a word's forms."""
        key = tuple(sorted(set(forms)))
        if key not in self._cache:
            indices = self._indices(key)
            if len(indices) > self.SAMPLE:
                step = len(indices) / self.SAMPLE
                indices = [indices[int(i * step)] for i in range(self.SAMPLE)]
            counts = Counter()
            for index in indices:
                counts.update(self._turkish[index])
            self._cache[key] = len(indices), counts
        return self._cache[key]

    def share(self, forms, turkish):
        """Share of the word's sentences translated with `turkish`, less what chance explains."""
        total, counts = self.translations(forms)
        if not total or not self._turkish:
            return 0.0
        key = fold(re.sub(r"\([^)]*\)", "", turkish))
        observed = counts[key] / total
        expected = self._frequency[key] / len(self._turkish)
        return max(0.0, observed - 1.5 * expected)

    def spelling(self, variants):
        """The variant used most; the first when none is."""
        return max(variants, key=lambda text: min((self._spellings[word] for word in words(text)), default=0))

    def occurrences(self, english):
        """Number of sentences with exactly this English word or phrase."""
        return len(self._indices([english]))

    def frequency(self, turkish):
        return self._frequency[fold(re.sub(r"\([^)]*\)", "", turkish))]
