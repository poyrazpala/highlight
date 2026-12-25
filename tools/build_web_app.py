#!/usr/bin/env python3
"""Assemble the web app for the Home Screen and the toolbar's userscript for Safari.

Both are static files made from the extension's toolbar, viewer and dictionary, to be served
from --base-url. The app itself works at any address; the userscript has to know its own.
"""

import argparse
import hashlib
import json
import shutil
from pathlib import Path
from urllib.parse import quote

from build_chrome_extension import ROOT, SAFARI, export_dictionary

# Raise with every release: the Userscripts app updates a script only to a higher version.
VERSION = "1.3.0"
BASE_URL = "https://poyrazpala.github.io/highlight/"

SHARED = ["content.js", "viewer.js", "viewer.css", "licenses.html"]


def part_name(key: str) -> str:
    """The dictionary part that holds `key`: its first two characters, as UserScript/shim.js has it."""
    return "-".join(f"{ord(character):x}" for character in key[:2])


def write_parts(dictionary: Path, directory: Path) -> list[str]:
    parts: dict[str, dict] = {}
    for key, entries in json.loads(dictionary.read_text(encoding="utf-8")).items():
        parts.setdefault(part_name(key), {})[key] = entries
    directory.mkdir()
    for name, entries in parts.items():
        text = json.dumps(entries, ensure_ascii=False, separators=(",", ":"))
        (directory / f"{name}.json").write_text(text, encoding="utf-8")
    return sorted(parts)


def write_userscript(output: Path, base_url: str, parts: list[str]) -> None:
    metadata = {
        "name": ["Highlight"],
        "description": ["Web sayfalarında kalemle boyadığın İngilizce kelimenin Türkçesini gösterir."],
        "version": [VERSION],
        "match": ["http://*/*", "https://*/*"],
        # The web app has the toolbar already.
        "exclude": [f"{base_url}*"],
        "run-at": ["document-end"],
        # The only place where the GM functions work; the page's security policy has no say there.
        "inject-into": ["content"],
        "noframes": [""],
        "grant": ["GM.getValue", "GM.setValue", "GM.deleteValue", "GM.xmlHttpRequest"],
        "updateURL": [f"{base_url}highlight.user.js"],
        "downloadURL": [f"{base_url}highlight.user.js"],
    }
    lines = [f"// @{key} {value}".rstrip() for key, values in metadata.items() for value in values]
    script = "\n".join([
        "// ==UserScript==", *lines, "// ==/UserScript==",
        "(() => {",
        f"const BASE = {json.dumps(base_url)};",
        f"const PARTS = new Set({json.dumps(' '.join(parts))}.split(\" \"));",
        (ROOT / "UserScript" / "shim.js").read_text(encoding="utf-8"),
        (ROOT / "ChromeExtension" / "backend.js").read_text(encoding="utf-8"),
        (SAFARI / "Resources" / "content.js").read_text(encoding="utf-8"),
        "})();", "",
    ])
    (output / "highlight.user.js").write_text(script, encoding="utf-8")


def write_service_worker(output: Path) -> int:
    """Name every file of the app in sw.js, and give it a version that changes with any of them."""
    files = sorted(path for path in output.rglob("*") if path.is_file() and path.name != "sw.js")
    digest = hashlib.sha256()
    names = ["./"]
    for path in files:
        name = path.relative_to(output).as_posix()
        names.append(quote(name))
        digest.update(name.encode() + b"\0" + hashlib.sha256(path.read_bytes()).digest())
    worker = (ROOT / "WebApp" / "sw.js").read_text(encoding="utf-8")
    digest.update(worker.encode())
    worker = worker.replace('"@VERSION@"', json.dumps(digest.hexdigest()[:16]))
    worker = worker.replace('["@FILES@"]', json.dumps(names))
    (output / "sw.js").write_text(worker, encoding="utf-8")
    return len(names)


def build(output: Path, base_url: str = BASE_URL) -> tuple[int, int]:
    if not base_url.endswith("/"):
        raise SystemExit("--base-url has to end with a slash")
    if output.exists():
        if not (output / "highlight.user.js").exists():
            raise SystemExit(f"{output} exists and is not a previous build; refusing to replace it")
        shutil.rmtree(output)
    ignore = shutil.ignore_patterns(".DS_Store", "*.svg")
    shutil.copytree(ROOT / "WebApp", output, ignore=ignore)
    shutil.copytree(SAFARI / "pdfjs", output / "pdfjs", ignore=ignore)
    for name in SHARED:
        shutil.copy(SAFARI / "Resources" / name, output / name)
    shutil.copy(ROOT / "ChromeExtension" / "backend.js", output / "backend.js")
    words = export_dictionary(ROOT / "Resources" / "en_tr.sqlite", output / "dictionary.json")
    files = write_service_worker(output)
    # What follows is for the userscript and not kept on the device by the app.
    parts = write_parts(output / "dictionary.json", output / "dictionary")
    write_userscript(output, base_url, parts)
    # GitHub Pages would otherwise run the files through Jekyll.
    (output / ".nojekyll").touch()
    return words, files


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--output", type=Path, default=ROOT / "build" / "web-app")
    parser.add_argument("--base-url", default=BASE_URL)
    arguments = parser.parse_args()
    words, files = build(arguments.output, arguments.base_url)
    print(f"{arguments.output}: {words} headwords, {files} files kept on the device")
