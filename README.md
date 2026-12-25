# Highlight

Highlight is an iOS & iPadOS English–Turkish study companion built around a **floating edge highlighter toolbar**—paint over words directly where you already read without manually importing files:

- **Safari Web Extension (`HighlightSafariExtension`):** Injects an edge-docked floating highlighter toolbar and freehand `<canvas>` brush onto any web article in Safari. Paint over a word or phrase with a finger or Apple Pencil to look it up in the offline EN–TR dictionary and save it to your vocabulary list. PDF links open in the extension's own viewer, because Safari does not let extensions draw over its built-in one.
- **Chrome Extension:** The same toolbar and PDF viewer for Chrome on a computer, with the dictionary bundled in.
- **Web app and userscript:** The PDF viewer as a web page to put on the Home Screen of an iPhone or iPad, and the toolbar as a script for the free [Userscripts](https://github.com/quoid/userscripts) app in Safari. Neither needs Xcode or an Apple developer account, and neither expires.
- **System-Wide Action Extension (`HighlightActionExtension` — *"Highlight ile Boya"*):** Opens over any PDF, article URL, or selected text from the iOS/iPadOS Share Sheet (Files, Books, Chrome, Mail, WhatsApp) with the same floating side toolbar and freehand highlighter layer—no library import needed.
- **Universal iPhone & iPad App (`Highlight`):** Collects all words painted across Safari and PDF overlays via the shared App Group (`group.com.poyrazpala.highlight`) for search, flashcard review, CSV export, and optional in-place PDF reading.

## Parts

| Part | Type | Responsibility |
| --- | --- | --- |
| **HighlightCore** | Swift Package | Shared models, offline dictionary access, stroke geometry, highlight/vocabulary persistence, converter client. |
| **Offline EN–TR Dictionary** | SQLite database | Read-only English–Turkish dictionary queried by normalized headword with lemmatized fallbacks. |
| **PPTX → PDF Converter Service** | FastAPI + LibreOffice | Converts uploaded `.pptx` decks to PDF over `POST /convert`; the app caches results for offline reading. |
| **Highlight Universal iOS/iPadOS App** | SwiftUI app + extensions | Safari floating brush toolbar, Share-Sheet PDF painting overlay (`Highlight ile Boya`), cross-surface vocabulary hub & flashcards. |

See [ARCHITECTURE.md](ARCHITECTURE.md) for design details.

## Repository layout

```
Packages/HighlightCore/   Swift package with shared logic and Swift Testing coverage
App/                      iPadOS SwiftUI app; App/project.yml is the XcodeGen spec
App/SafariExtension/      Toolbar and PDF viewer, shared by the Safari and Chrome extensions
ChromeExtension/          Chrome's manifest and the dictionary/storage backend in JavaScript
WebApp/                   Start screen, storage and offline support of the web app
UserScript/               What the toolbar needs to run in the Userscripts app
Resources/en_tr.sqlite    Offline EN–TR SQLite dictionary bundled with the app
tools/                    Dictionary builder (build_dict.py), its curated entries and tests
extension-tests/          Tests of the toolbar, PDF viewer, lookup and storage, in WebKit and Chromium
converter-service/        FastAPI + LibreOffice PPTX → PDF service, Dockerfile and tests
```

## Requirements

- Xcode 16+ (iOS 17 SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) for the app
- Swift 5.9+; macOS 14+ for running package tests
- Python 3.11+ for dictionary tooling and the converter service
- LibreOffice (`soffice`) for PPTX conversion; Docker optional

## Quickstart

### 1. HighlightCore tests

With Xcode 16+:

```sh
swift test --package-path Packages/HighlightCore
```

The lookup exists in Swift (Safari, the app) and JavaScript (Chrome). Both run the cases in `Tests/HighlightCoreTests/Fixtures/lookup-cases.json`; the JavaScript side needs Node 20+.

The toolbar and the PDF viewer are tested in WebKit (Safari's engine) and Chromium, and the built extension in Chromium:

```sh
cd extension-tests
npm ci && npx playwright install chromium webkit
npm test
```

WebKit on a computer is not Safari on an iPad: the extension's own side (permissions, the native dictionary, Apple Pencil) still has to be tried on a device.

With CommandLineTools only (the Swift Testing macro plugin ships under `.../host/plugins/testing`):

```sh
DYLD_LIBRARY_PATH=/Library/Developer/CommandLineTools/usr/lib/swift/host \
  swift test --package-path Packages/HighlightCore \
  -Xswiftc -plugin-path \
  -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

### 2. Offline EN–TR dictionary

`Resources/en_tr.sqlite` is ready to use. To rebuild it (about 1.1 GB of downloads, then two minutes):

```sh
tools/fetch_sources.sh        # downloads the open sources to build/sources
python3 tools/build_dict.py   # writes Resources/en_tr.sqlite
python3 tools/test_build_dict.py
```

To correct a translation, edit `tools/curated_en_tr.txt`; its header explains the format.

### Where the translations come from

- [Wiktionary](https://www.wiktionary.org/) (English and Turkish editions), extracted by [Wiktextract](https://github.com/tatuylonen/wiktextract) and provided by [Kaikki.org](https://kaikki.org/), under [CC BY-SA](https://en.wiktionary.org/wiki/Wiktionary:Copyrights).
- `tools/curated_en_tr.txt`: about 5,400 lines written for this project, for words the open sources lack or translate poorly. They were not taken from a published dictionary and have not been reviewed by a lexicographer.
- [Tatoeba](https://tatoeba.org/) sentence pairs ([CC BY 2.0 FR](https://tatoeba.org/en/terms_of_use)) decide the order of the meanings; no sentences are included.

The database itself is therefore available under CC BY-SA.

### 3. PPTX → PDF converter service

Run locally with uvicorn:

```sh
cd converter-service
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8080
```

Or with Docker:

```sh
docker build -t highlight-converter converter-service
docker run --rm -p 8080:8080 highlight-converter
```

Run the converter tests (from the repository root):

```sh
python3 converter-service/tests/test_converter.py -v
```

The FastAPI endpoint tests are skipped unless `fastapi`, `httpx` and `python-multipart` are installed.

### 4. iPadOS app

Generate the Xcode project and open it:

```sh
cd App
xcodegen generate
open Highlight.xcodeproj
```

Select an iPad device or Simulator destination and run the `Highlight` scheme. In the reader:

- **Apple Pencil** draws highlighter strokes directly; a finger pans and zooms the PDF (and taps existing highlights).
- The **Parmakla Boyama** toolbar toggle enables finger drawing as well.
- In Safari, choose **Kalem** on the toolbar to paint. Two fingers scroll the page meanwhile; once an Apple Pencil has painted, one finger scrolls too.
- **Import Web Article** accepts an http(s) URL, extracts the readable article and saves it to the library as a PDF.

The app expects the converter at `http://localhost:8080` by default; change it in the library's converter settings when running on a physical iPad.

### 5. Chrome extension

```sh
python3 tools/build_chrome_extension.py
```

Open `chrome://extensions`, turn on **Developer mode**, choose **Load unpacked** and select `build/chrome-extension`. To paint PDFs stored on your computer, also turn on **Allow access to file URLs** in the extension's details.

### 6. Web app and userscript for iPhone and iPad

```sh
python3 tools/build_web_app.py --base-url https://poyrazpala.github.io/highlight/
```

`build/web-app` is then a folder of static files for that address.

- **Web app:** open the address in Safari, choose **Share → Add to Home Screen**, and open it from there. It keeps itself, the dictionary and the opened PDFs on the device and works offline after the first visit. Web pages may not read other sites' PDFs, so a PDF from the web has to be saved to Files first.
- **Userscript:** `guide.html` explains step by step how to add `highlight.user.js` to the Userscripts app. The script downloads the parts of the dictionary it needs from the same address, so it needs a network. Its highlights are stored by the Userscripts app, apart from those of the web app.

Raise `VERSION` in `tools/build_web_app.py` with every release; Userscripts updates only to a higher version.

## Status

All four parts are implemented: HighlightCore, the offline EN–TR dictionary, the PPTX → PDF converter service and the iPadOS app.
