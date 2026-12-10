#!/usr/bin/env python3
"""Build the offline English-Turkish dictionary SQLite database.

The generated database matches HighlightCore's ``SQLiteDictionaryStore``:

    entries(id, headword, normalized, pos, ipa, meanings_json, examples_json, freq_rank)
    idx_entries_normalized on entries(normalized)

Inputs are JSONL files. Seed lines use the keys ``headword``, ``pos``, ``ipa``,
``meanings``, ``examples`` and ``freq_rank``. Kaikki lines are records from the
kaikki.org English Wiktionary dump; entries carrying Turkish translations are
extracted. ``.jsonl.gz`` inputs are streamed through :mod:`gzip`.

Only the Python standard library is used.
"""

import argparse
import gzip
import json
import re
import sqlite3
from pathlib import Path

SCHEMA_SQL = """
CREATE TABLE IF NOT EXISTS entries (
    id INTEGER PRIMARY KEY,
    headword TEXT NOT NULL,
    normalized TEXT NOT NULL,
    pos TEXT NOT NULL,
    ipa TEXT,
    meanings_json TEXT NOT NULL,
    examples_json TEXT,
    freq_rank INTEGER DEFAULT 999999
);
"""

INDEX_SQL = "CREATE INDEX IF NOT EXISTS idx_entries_normalized ON entries(normalized);"

INSERT_SQL = """
INSERT OR REPLACE INTO entries
    (id, headword, normalized, pos, ipa, meanings_json, examples_json, freq_rank)
VALUES (?, ?, ?, ?, ?, ?, ?, ?);
"""

DEFAULT_FREQ_RANK = 999_999


def normalize_headword(value):
    """Normalize a headword the same way HighlightCore's ``Lemmatizer`` does.

    Hyphenated line breaks are joined, whitespace is collapsed, outer
    punctuation and whitespace are trimmed, and the result is lowercased.
    """
    if value is None:
        return ""
    text = str(value)
    text = re.sub(r"-\s*\n\s*", "", text)
    text = re.sub(r"\s+", " ", text)
    text = text.strip()
    text = re.sub(r"^[^\w\s]+", "", text)
    text = re.sub(r"[^\w\s]+$", "", text)
    text = text.strip()
    return text.lower()


def clean_headword(value):
    """Collapse whitespace in a display headword while preserving its case."""
    if value is None:
        return ""
    return re.sub(r"\s+", " ", str(value)).strip()


def unique_strings(values):
    """Return non-empty strings without duplicates, preserving first-seen order."""
    result = []
    seen = set()
    for value in values or []:
        if value is None:
            continue
        text = str(value).strip()
        if text and text not in seen:
            seen.add(text)
            result.append(text)
    return result


def encode_strings(values):
    """Encode a string list exactly like a compact JSON array."""
    return json.dumps(values, ensure_ascii=False, separators=(",", ":"))


def open_jsonl(path):
    """Open a JSONL file for text reading, transparently handling gzip."""
    path = Path(path)
    if path.suffix == ".gz":
        return gzip.open(path, "rt", encoding="utf-8")
    return path.open("r", encoding="utf-8")


def iter_jsonl(path):
    """Yield decoded JSON records from a JSONL or JSONL.GZ file."""
    with open_jsonl(path) as handle:
        for line_number, line in enumerate(handle, start=1):
            line = line.strip()
            if not line:
                continue
            try:
                yield json.loads(line)
            except json.JSONDecodeError as error:
                raise ValueError(f"{path}:{line_number}: invalid JSON: {error}") from error


def _freq_rank(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return DEFAULT_FREQ_RANK


def seed_entry(record):
    """Convert one seed JSONL record into a dictionary entry, or ``None``."""
    headword = clean_headword(record.get("headword") or record.get("word"))
    normalized = normalize_headword(headword)
    meanings = unique_strings(record.get("meanings"))
    if not normalized or not meanings:
        return None

    ipa = record.get("ipa")
    ipa = str(ipa).strip() if ipa else None
    return {
        "headword": headword,
        "normalized": normalized,
        "pos": clean_headword(record.get("pos")) or "unknown",
        "ipa": ipa or None,
        "meanings": meanings,
        "examples": unique_strings(record.get("examples")),
        "freq_rank": _freq_rank(record.get("freq_rank")),
    }


def _first_ipa(record):
    for sound in record.get("sounds") or []:
        if isinstance(sound, dict):
            ipa = sound.get("ipa")
            if isinstance(ipa, str) and ipa.strip():
                return ipa.strip()
    return None


def _turkish_meanings(record):
    meanings = []
    sources = [record, *(record.get("senses") or [])]
    for source in sources:
        if not isinstance(source, dict):
            continue
        for translation in source.get("translations") or []:
            if not isinstance(translation, dict):
                continue
            if translation.get("lang_code") == "tr" or translation.get("code") == "tr":
                meanings.append(translation.get("word"))
    return unique_strings(meanings)


def kaikki_entry(record):
    """Extract a dictionary entry from a kaikki.org record, or ``None``.

    Only entries with at least one Turkish translation are kept. The part of
    speech and the first IPA found under ``sounds`` are carried over.
    """
    headword = clean_headword(record.get("word"))
    normalized = normalize_headword(headword)
    meanings = _turkish_meanings(record)
    if not normalized or not meanings:
        return None

    return {
        "headword": headword,
        "normalized": normalized,
        "pos": clean_headword(record.get("pos")) or "unknown",
        "ipa": _first_ipa(record),
        "meanings": meanings,
        "examples": [],
        "freq_rank": DEFAULT_FREQ_RANK,
    }


def load_entries(seed_paths=(), kaikki_paths=(), turkish_wiktionary_paths=()):
    """Load seed entries and translations, then fill gaps with Turkish glosses."""
    entries = []
    for path in seed_paths or []:
        for record in iter_jsonl(path):
            entry = seed_entry(record)
            if entry is not None:
                entries.append(entry)
    for path in kaikki_paths or []:
        for record in iter_jsonl(path):
            entry = kaikki_entry(record)
            if entry is not None:
                entries.append(entry)
    primary_headwords = {entry["normalized"] for entry in entries}
    for path in turkish_wiktionary_paths:
        for record in iter_jsonl(path):
            if record.get("lang_code") != "en" or record.get("pos") in {
                "name", "abbrev", "symbol", "character", "punctuation",
            }:
                continue
            if normalize_headword(clean_headword(record.get("word"))) in primary_headwords:
                continue
            meanings = [
                gloss
                for sense in record.get("senses", [])
                if not {"form-of", "alt-of", "abbreviation", "no-gloss"}.intersection(sense.get("tags", []))
                for gloss in sense.get("glosses", [])
                if gloss.casefold().strip() != record["word"].casefold().strip()
            ]
            entry = seed_entry({
                "word": record.get("word"),
                "pos": record.get("pos"),
                "ipa": _first_ipa(record),
                "meanings": meanings,
            })
            if entry is not None:
                entries.append(entry)
    return entries


def build_database(seed_paths=(), kaikki_paths=(), output_path=None, *, turkish_wiktionary_paths=()):
    """Build the dictionary database atomically and return the entry count."""
    if output_path is None:
        raise ValueError("output_path is required")

    output_path = Path(output_path)
    entries = load_entries(seed_paths, kaikki_paths, turkish_wiktionary_paths)
    output_path.parent.mkdir(parents=True, exist_ok=True)

    temp_path = output_path.with_name(output_path.name + ".tmp")
    temp_path.unlink(missing_ok=True)

    connection = None
    try:
        connection = sqlite3.connect(temp_path)
        connection.execute(SCHEMA_SQL)
        connection.execute(INDEX_SQL)

        rows = []
        for entry_id, entry in enumerate(entries, start=1):
            rows.append(
                (
                    entry_id,
                    entry["headword"],
                    entry["normalized"],
                    entry["pos"],
                    entry["ipa"],
                    encode_strings(entry["meanings"]),
                    encode_strings(entry["examples"]) if entry["examples"] else None,
                    entry["freq_rank"],
                )
            )

        with connection:
            connection.executemany(INSERT_SQL, rows)
        connection.close()
        connection = None

        temp_path.replace(output_path)
    except BaseException:
        if connection is not None:
            connection.close()
        temp_path.unlink(missing_ok=True)
        temp_path.with_name(temp_path.name + "-journal").unlink(missing_ok=True)
        raise

    return len(entries)


def parse_args(argv=None):
    parser = argparse.ArgumentParser(
        description="Build the offline English-Turkish SQLite dictionary."
    )
    parser.add_argument(
        "--seed",
        action="append",
        default=[],
        metavar="JSONL",
        help="Seed JSONL file (repeatable).",
    )
    parser.add_argument(
        "--kaikki",
        action="append",
        default=[],
        metavar="JSONL",
        help="kaikki.org English Wiktionary JSONL or JSONL.GZ file (repeatable).",
    )
    parser.add_argument(
        "--turkish-wiktionary",
        action="append",
        default=[],
        metavar="JSONL",
        help="Turkish Wiktionary JSONL or JSONL.GZ file with Turkish definitions for English words.",
    )
    parser.add_argument(
        "--output",
        required=True,
        type=Path,
        metavar="SQLITE",
        help="Destination SQLite database path.",
    )
    args = parser.parse_args(argv)
    if not (args.seed or args.kaikki or args.turkish_wiktionary):
        parser.error("provide at least one dictionary input")
    return args


def main(argv=None):
    args = parse_args(argv)
    count = build_database(
        args.seed, args.kaikki, args.output,
        turkish_wiktionary_paths=args.turkish_wiktionary,
    )
    size = args.output.stat().st_size
    print(f"Wrote {count} entries to {args.output} ({size} bytes).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
