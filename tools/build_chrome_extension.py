#!/usr/bin/env python3
"""Assemble the Chrome extension: shared toolbar and PDF viewer + ChromeExtension/ + dictionary."""

import argparse
import json
import shutil
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SAFARI = ROOT / "App" / "SafariExtension"


def export_dictionary(database: Path, output: Path) -> int:
    """Write {normalized: [[pos, ipa, meanings, headword if it differs], ...]} in display order."""
    entries: dict[str, list] = {}
    with sqlite3.connect(f"file:{database}?mode=ro", uri=True) as connection:
        rows = connection.execute(
            "SELECT normalized, headword, pos, ipa, meanings_json FROM entries ORDER BY freq_rank, id"
        )
        for normalized, headword, pos, ipa, meanings in rows:
            entry = [pos, ipa or "", json.loads(meanings)]
            entries.setdefault(normalized, []).append(entry if headword == normalized else [*entry, headword])
    output.write_text(json.dumps(entries, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    return len(entries)


def build(output: Path) -> int:
    if output.exists():
        if not (output / "manifest.json").exists():
            raise SystemExit(f"{output} exists and is not a previous build; refusing to replace it")
        shutil.rmtree(output)
    # Shared files first: ChromeExtension/ supplies its own manifest over Safari's.
    ignore = shutil.ignore_patterns(".DS_Store")
    shutil.copytree(SAFARI / "Resources", output, ignore=ignore)
    shutil.copytree(SAFARI / "pdfjs", output / "pdfjs", ignore=ignore)
    shutil.copytree(ROOT / "ChromeExtension", output, ignore=ignore, dirs_exist_ok=True)
    return export_dictionary(ROOT / "Resources" / "en_tr.sqlite", output / "dictionary.json")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "build" / "chrome-extension")
    arguments = parser.parse_args()
    count = build(arguments.output)
    print(f"{arguments.output}: {count} headwords")
