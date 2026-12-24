"""Tests for the dictionary builder and for the dictionary it built.

    python3 tools/test_build_dict.py
"""

import json
import re
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
sys.path.insert(0, str(TOOLS))

import build_dict  # noqa: E402
import turkish as tr  # noqa: E402
import wiktionary  # noqa: E402
from corpus import Corpus  # noqa: E402
from english import normalize, suffix_bases  # noqa: E402

CASES = json.loads(
    (ROOT / "Packages/HighlightCore/Tests/HighlightCoreTests/Fixtures/lookup-cases.json").read_text(encoding="utf-8")
)


class EnglishRules(unittest.TestCase):
    def test_normalize_matches_the_apps(self):
        for raw, joined, hyphenated in CASES["normalize"]:
            with self.subTest(raw):
                self.assertEqual(normalize(raw), joined)
                self.assertEqual(normalize(raw, "-"), hyphenated)

    def test_suffix_bases_match_the_apps(self):
        for word, bases in CASES["bases"]:
            with self.subTest(word):
                self.assertEqual(suffix_bases(word), bases)


class TurkishRules(unittest.TestCase):
    def test_past_tense(self):
        for infinitive, past in [
            ("görmek", "gördü"), ("anlamak", "anladı"), ("bırakmak", "bıraktı"), ("yardım etmek", "yardım etti"),
            ("uyumak", "uyudu"), ("içmek", "içti"), ("testere", None),
        ]:
            with self.subTest(infinitive):
                self.assertEqual(tr.past_tense(infinitive), past)

    def test_lowercases_dotted_and_dotless_i(self):
        self.assertEqual(tr.lower("IŞIK İĞNE"), "ışık iğne")

    def test_finds_inflected_words_in_a_sentence(self):
        lexicon = tr.Lexicon(["görmek", "kitap", "e-posta", "web sitesi", "atmak", "adam", "gitmek"])
        found = lexicon.analyze(tr.tokenize("Adam kitabı gördü, e-postayı açıp web sitesine gidiyor."))
        self.assertEqual(found, {"adam", "kitap", "görmek", "e-posta", "web sitesi", "gitmek"})


class CorpusCounts(unittest.TestCase):
    def test_share_measures_how_often_words_go_together(self):
        pairs = [("I see a dog", "Bir köpek görüyorum")] * 3 + [("I see a cat", "Bir kedi görüyorum")] * 7
        corpus = Corpus(pairs, tr.Lexicon(["köpek", "kedi"]))
        self.assertGreater(corpus.share(["dog"], "köpek"), 0.5)
        self.assertEqual(corpus.share(["dog"], "kedi"), 0)
        self.assertEqual(corpus.occurrences("see a dog"), 3)


class WiktionaryRecords(unittest.TestCase):
    def test_gloss_terms(self):
        self.assertEqual(wiktionary.gloss_terms("(film) to direct; to manage, govern"), (["direct", "manage", "govern"], True))

    def test_clean_turkish(self):
        self.assertEqual(wiktionary.clean_turkish(" [[masa]] ;"), "masa")
        self.assertIsNone(wiktionary.clean_turkish("{{bozuk}}"))


class Builder(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name)

    def write(self, name, lines):
        path = self.directory / name
        path.write_text(
            "\n".join(line if isinstance(line, str) else json.dumps(line, ensure_ascii=False) for line in lines) + "\n",
            encoding="utf-8",
        )
        return path

    def build(self, english=(), turkish=(), curated=(), seeds=()):
        output = self.directory / "out.sqlite"
        build_dict.build_database(
            build_dict.Sources(
                seeds=[self.write("seeds.jsonl", seeds)] if seeds else [],
                curated=self.write("curated.txt", curated) if curated else None,
                english=self.write("en.jsonl", english) if english else None,
                turkish=self.write("tr.jsonl", turkish) if turkish else None,
            ),
            output,
        )
        connection = sqlite3.connect(output)
        self.addCleanup(connection.close)
        rows = connection.execute("SELECT normalized, headword, pos, meanings_json FROM entries ORDER BY freq_rank, id")
        return [(normalized, headword, pos, json.loads(meanings)) for normalized, headword, pos, meanings in rows]

    @staticmethod
    def word(word, pos, turkish=(), forms=(), **sense):
        return {
            "word": word, "pos": pos, "lang_code": "en", "senses": [{"glosses": ["…"], **sense}],
            "translations": [{"lang_code": "tr", "word": each} for each in turkish],
            "forms": [{"form": form, "tags": tags} for form, tags in forms],
        }

    def test_irregular_past_stands_beside_its_lookalike(self):
        rows = self.build(english=[
            self.word("see", "verb", ["görmek"], [("saw", ["past"]), ("seen", ["past", "participle"])]),
            self.word("saw", "noun", ["testere"]),
        ])
        self.assertCountEqual(
            [row for row in rows if row[0] == "saw"],
            [("saw", "see", "verb", ["gördü"]), ("saw", "saw", "noun", ["testere"])],
        )

    def test_regular_forms_get_no_row(self):
        rows = self.build(english=[self.word("walk", "verb", ["yürümek"], [("walked", ["past"])])])
        self.assertEqual([row[0] for row in rows], ["walk"])

    def test_other_spelling_leads_to_the_word(self):
        rows = self.build(english=[
            self.word("recognize", "verb", ["tanımak"]),
            self.word("recognise", "verb", alt_of=[{"word": "recognize"}], tags=["alt-of", "UK"]),
        ])
        self.assertIn(("recognise", "recognize", "verb", ["tanımak"]), rows)

    def test_translation_of_another_part_of_speech_is_dropped(self):
        rows = self.build(
            english=[self.word("tree", "noun", ["ağaç"]), self.word("tree", "verb", ["ağaç"])],
            turkish=[{"word": "ağaç", "pos": "noun", "lang_code": "tr", "senses": [{"glosses": ["tree"]}]}],
        )
        self.assertEqual(rows, [("tree", "tree", "noun", ["ağaç"])])

    def test_curated_lines(self):
        english = [self.word("lie", "verb", ["yalanlamak", "yatmak"]), self.word("lie", "noun", ["yalan"])]
        rows = self.build(english=english, curated=[
            "# a comment", "lie | verb! | yalan söylemek, (on a bed, floor) uzanmak", "lie | noun- | *",
            "lay < lie | verb! | uzandı",
        ])
        self.assertCountEqual(rows, [
            ("lie", "lie", "verb", ["yalan söylemek", "(on a bed, floor) uzanmak"]), ("lay", "lie", "verb", ["uzandı"]),
        ])

    def test_broken_curated_line_is_reported_with_its_number(self):
        with self.assertRaisesRegex(ValueError, r"curated\.txt:2: expected"):
            self.build(curated=["a | det! | bir", "broken line"])

    def test_broken_source_is_reported_and_leaves_the_old_dictionary(self):
        self.build(curated=["dog | noun! | köpek"])
        before = (self.directory / "out.sqlite").read_bytes()
        with self.assertRaisesRegex(ValueError, "invalid JSON"):
            self.build(english=["{not json"])
        self.assertEqual((self.directory / "out.sqlite").read_bytes(), before)
        self.assertEqual(list(self.directory.glob("*.tmp*")), [])


class ShippedDictionary(unittest.TestCase):
    """The data readers see. A failure here means the dictionary should not be released."""

    @classmethod
    def setUpClass(cls):
        connection = sqlite3.connect(f"file:{ROOT / 'Resources/en_tr.sqlite'}?mode=ro", uri=True)
        cls.integrity = connection.execute("PRAGMA integrity_check").fetchone()[0]
        cls.rows = [
            (*row, json.loads(meanings))
            for *row, meanings in connection.execute(
                "SELECT normalized, headword, pos, freq_rank, meanings_json FROM entries ORDER BY id"
            )
        ]
        connection.close()
        cls.known = {row[0] for row in cls.rows}

    def test_file_is_sound_and_complete(self):
        self.assertEqual(self.integrity, "ok")
        self.assertGreater(len(self.known), 60_000)

    def test_keys_are_what_the_apps_look_up(self):
        self.assertEqual([word for word in self.known if normalize(word) != word], [])

    def test_every_row_has_clean_meanings(self):
        broken = [
            (word, meaning) for word, *_, meanings in self.rows for meaning in meanings or [""]
            if not meaning.strip() or meaning != meaning.strip() or re.search(r"[{}\[\]<>|=*#\n]", meaning)
        ]
        self.assertEqual(broken, [])

    def test_no_grammar_notes_instead_of_translations(self):
        notes = [(row[0], m) for row in self.rows for m in row[-1] if wiktionary.INFLECTION_NOTE.search(m)]
        self.assertEqual(notes, [])

    def test_meanings_are_not_repeated(self):
        repeated = [row[0] for row in self.rows if len({tr.fold(m) for m in row[-1]}) != len(row[-1])]
        self.assertEqual(repeated, [])

    def test_rows_of_a_word_share_one_rank(self):
        ranks = {}
        for word, _, _, rank, _ in self.rows:
            ranks.setdefault(word, set()).add(rank)
        self.assertEqual([word for word, found in ranks.items() if len(found) > 1], [])

    def test_crude_words_never_stand_alone_for_a_common_word(self):
        common = [row for row in self.rows if row[3] < 5_000]
        self.assertEqual([row[0] for row in common if all(build_dict.VULGAR.search(tr.fold(m)) for m in row[-1])], [])

    def test_common_words_are_covered(self):
        lines = (TOOLS / "common_words.txt").read_text(encoding="utf-8").splitlines()
        words = [normalize(word) for line in lines if not line.startswith("#") for word in line.split()]
        self.assertGreater(len(words), 2_000)
        self.assertEqual(
            [word for word in words if word not in self.known and not self.known.intersection(suffix_bases(word))], []
        )


if __name__ == "__main__":
    unittest.main()
