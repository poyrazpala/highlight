"""Tests for the offline English-Turkish dictionary build pipeline."""

import gzip
import json
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_dict  # noqa: E402  (import after sys.path setup)

RESOURCES_DATABASE = TOOLS_DIR.parent / "Resources" / "en_tr.sqlite"


class BuildDictTests(unittest.TestCase):
    def setUp(self):
        self._temp = tempfile.TemporaryDirectory()
        self.addCleanup(self._temp.cleanup)
        self.directory = Path(self._temp.name)

    def write_jsonl(self, name, records):
        path = self.directory / name
        with path.open("w", encoding="utf-8") as handle:
            for record in records:
                handle.write(json.dumps(record, ensure_ascii=False) + "\n")
        return path

    def write_gzip_jsonl(self, name, records):
        path = self.directory / name
        with gzip.open(path, "wt", encoding="utf-8") as handle:
            for record in records:
                handle.write(json.dumps(record, ensure_ascii=False) + "\n")
        return path

    def connect(self, database):
        connection = sqlite3.connect(database)
        self.addCleanup(connection.close)
        return connection

    def test_normalization_matches_highlight_core(self):
        self.assertEqual(build_dict.normalize_headword('  "Hello,"  '), "hello")
        self.assertEqual(build_dict.normalize_headword("algo-\nrithm"), "algorithm")
        self.assertEqual(build_dict.normalize_headword("  Multiple   Spaces "), "multiple spaces")
        self.assertEqual(build_dict.normalize_headword("Carry Out"), "carry out")
        self.assertEqual(build_dict.normalize_headword(""), "")

    def test_seed_build_creates_expected_rows(self):
        seed = self.write_jsonl(
            "seed.jsonl",
            [
                {
                    "headword": "  Analyze  ",
                    "pos": "verb",
                    "ipa": "ˈænəlaɪz",
                    "meanings": ["incelemek", "çözümlemek", "incelemek"],
                    "examples": ["analyze the data", "analyze the data"],
                    "freq_rank": 12,
                },
                {
                    "headword": "hypothesis",
                    "pos": "noun",
                    "ipa": "haɪˈpɑːθəsɪs",
                    "meanings": ["hipotez", "varsayım"],
                    "examples": [],
                    "freq_rank": 34,
                },
            ],
        )
        output = self.directory / "dictionary.sqlite"

        count = build_dict.build_database([seed], [], output)

        self.assertEqual(count, 2)
        rows = self.connect(output).execute(
            "SELECT headword, normalized, pos, ipa, meanings_json, examples_json, freq_rank "
            "FROM entries ORDER BY id;"
        ).fetchall()
        self.assertEqual(
            rows[0],
            (
                "Analyze",
                "analyze",
                "verb",
                "ˈænəlaɪz",
                '["incelemek","çözümlemek"]',
                '["analyze the data"]',
                12,
            ),
        )
        self.assertEqual(
            rows[1],
            ("hypothesis", "hypothesis", "noun", "haɪˈpɑːθəsɪs", '["hipotez","varsayım"]', None, 34),
        )

    def test_kaikki_jsonl_extracts_turkish_translations(self):
        kaikki = self.write_jsonl(
            "kaikki.jsonl",
            [
                {
                    "word": "run",
                    "pos": "verb",
                    "sounds": [{"ipa": "rʌn"}, {"ipa": "ignored"}],
                    "senses": [
                        {
                            "translations": [
                                {"lang_code": "tr", "word": "koşmak"},
                                {"lang_code": "en", "word": "to run"},
                                {"code": "tr", "word": "çalıştırmak"},
                            ]
                        },
                        {"translations": [{"lang_code": "tr", "word": "koşmak"}]},
                    ],
                },
                {
                    "word": "untranslated",
                    "pos": "noun",
                    "sounds": [{"ipa": "ʌn"}],
                    "senses": [{"translations": [{"lang_code": "de", "word": "unübersetzt"}]}],
                },
            ],
        )
        output = self.directory / "kaikki.sqlite"

        count = build_dict.build_database([], [kaikki], output)

        self.assertEqual(count, 1)
        row = self.connect(output).execute(
            "SELECT headword, normalized, pos, ipa, meanings_json, freq_rank FROM entries;"
        ).fetchone()
        self.assertEqual(row[0:4], ("run", "run", "verb", "rʌn"))
        self.assertEqual(json.loads(row[4]), ["koşmak", "çalıştırmak"])
        self.assertEqual(row[5], build_dict.DEFAULT_FREQ_RANK)

    def test_kaikki_top_level_translations_do_not_use_english_sense_as_meaning(self):
        record = {
            "word": "question",
            "pos": "noun",
            "translations": [
                {"code": "tr", "word": "soru"},
                {"code": "tr", "sense": "an inquiry"},
                {"code": "de", "word": "Frage"},
            ],
            "senses": [{"translations": [{"lang_code": "tr", "word": "sual"}]}],
        }
        self.assertEqual(build_dict.kaikki_entry(record)["meanings"], ["soru", "sual"])

    def test_kaikki_gzip_is_streamed(self):
        kaikki = self.write_gzip_jsonl(
            "kaikki.jsonl.gz",
            [
                {
                    "word": "Hypothesis",
                    "pos": "noun",
                    "sounds": [{"ipa": "haɪˈpɑːθəsɪs"}],
                    "senses": [{"translations": [{"code": "tr", "word": "hipotez"}]}],
                }
            ],
        )
        output = self.directory / "gzip.sqlite"

        count = build_dict.build_database([], [kaikki], output)

        self.assertEqual(count, 1)
        row = self.connect(output).execute(
            "SELECT headword, normalized, meanings_json FROM entries;"
        ).fetchone()
        self.assertEqual(row, ("Hypothesis", "hypothesis", '["hipotez"]'))

    def test_turkish_wiktionary_fills_missing_headwords(self):
        seed = self.write_jsonl("seed.jsonl", [{"word": "scene", "meanings": ["sahne"]}])
        source = self.write_jsonl("turkish.jsonl", [
            {"word": "scene", "lang_code": "en", "pos": "noun", "senses": [{"glosses": ["görünüm"]}]},
            {"word": "interpretation", "lang_code": "en", "pos": "noun", "senses": [
                {"glosses": ["yorum", "yorumlama"]},
                {"glosses": ["başka yazım"], "tags": ["alt-of"]},
            ]},
            {"word": "London", "lang_code": "en", "pos": "name", "senses": [{"glosses": ["Londra"]}]},
        ])
        output = self.directory / "dictionary.sqlite"
        build_dict.build_database([seed], [], output, turkish_wiktionary_paths=[source])
        rows = self.connect(output).execute(
            "SELECT normalized, meanings_json FROM entries ORDER BY id"
        ).fetchall()
        self.assertEqual([(word, json.loads(meanings)) for word, meanings in rows], [
            ("scene", ["sahne"]), ("interpretation", ["yorum", "yorumlama"]),
        ])

    def test_duplicate_meanings_are_removed_preserving_order(self):
        self.assertEqual(
            build_dict.unique_strings(["beta", "alpha", "beta", " gamma ", "", None, "alpha"]),
            ["beta", "alpha", "gamma"],
        )

    def test_schema_and_index_match_highlight_core(self):
        seed = self.write_jsonl(
            "seed.jsonl",
            [
                {
                    "headword": "method",
                    "pos": "noun",
                    "ipa": "ˈmeθəd",
                    "meanings": ["yöntem"],
                    "examples": ["a reliable method"],
                    "freq_rank": 5,
                }
            ],
        )
        output = self.directory / "schema.sqlite"
        build_dict.build_database([seed], [], output)
        connection = self.connect(output)

        columns = connection.execute("PRAGMA table_info(entries);").fetchall()
        self.assertEqual(
            [(row[1], row[2], row[3], row[4], row[5]) for row in columns],
            [
                ("id", "INTEGER", 0, None, 1),
                ("headword", "TEXT", 1, None, 0),
                ("normalized", "TEXT", 1, None, 0),
                ("pos", "TEXT", 1, None, 0),
                ("ipa", "TEXT", 0, None, 0),
                ("meanings_json", "TEXT", 1, None, 0),
                ("examples_json", "TEXT", 0, None, 0),
                ("freq_rank", "INTEGER", 0, "999999", 0),
            ],
        )

        indexes = {row[1] for row in connection.execute("PRAGMA index_list(entries);")}
        self.assertIn("idx_entries_normalized", indexes)
        indexed_columns = connection.execute(
            "PRAGMA index_info(idx_entries_normalized);"
        ).fetchall()
        self.assertEqual([row[2] for row in indexed_columns], ["normalized"])

    def test_resources_database_is_queryable(self):
        self.assertTrue(
            RESOURCES_DATABASE.exists(), f"missing generated database: {RESOURCES_DATABASE}"
        )
        connection = sqlite3.connect(f"file:{RESOURCES_DATABASE}?mode=ro", uri=True)
        self.addCleanup(connection.close)

        count = connection.execute("SELECT COUNT(*) FROM entries;").fetchone()[0]
        self.assertGreaterEqual(count, 150)

        rows = connection.execute(
            "SELECT headword, normalized, meanings_json FROM entries "
            "WHERE normalized = ? ORDER BY freq_rank, id;",
            ("analyze",),
        ).fetchall()
        self.assertTrue(rows)
        self.assertEqual(rows[0][0], "analyze")
        self.assertIn("incelemek", json.loads(rows[0][2]))

        phrase = connection.execute(
            "SELECT meanings_json FROM entries WHERE normalized = ?;", ("carry out",)
        ).fetchone()
        self.assertIsNotNone(phrase)
        self.assertIn("yürütmek", json.loads(phrase[0]))

        bad_normalized = connection.execute(
            "SELECT COUNT(*) FROM entries WHERE normalized != lower(trim(normalized)) "
            "OR normalized LIKE '%  %';"
        ).fetchone()[0]
        self.assertEqual(bad_normalized, 0)

        indexes = {row[1] for row in connection.execute("PRAGMA index_list(entries);")}
        self.assertIn("idx_entries_normalized", indexes)


if __name__ == "__main__":
    unittest.main()
