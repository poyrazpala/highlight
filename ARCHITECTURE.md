# Architecture

Highlight turns an Apple Pencil highlighter stroke into structured vocabulary data. The system is split into four parts so the iPad app stays thin while expensive work (dictionary lookup, PDF conversion) can run offline or on a small local service.

## 1. HighlightCore (Swift Package)

Location: `Packages/HighlightCore`

A platform-neutral Swift package targeting iOS 17 and macOS 14, so all logic can be tested on a Mac without a simulator.

### Dictionary

- `DictionaryEntry` / `PartOfSpeechMeaning` are the value types for one headword and its senses.
- `SQLiteDictionaryStore` opens the bundled SQLite file **read-only** and serializes access with a lock (`SQLITE_OPEN_FULLMUTEX` as a second guard). The schema is:

  ```sql
  entries(id INTEGER PRIMARY KEY,
          headword TEXT NOT NULL,
          normalized TEXT NOT NULL,
          pos TEXT NOT NULL,
          ipa TEXT,
          meanings_json TEXT NOT NULL,
          examples_json TEXT,
          freq_rank INTEGER DEFAULT 999999)
  ```

  with an index on `normalized`. `createDatabase(at:entries:)` builds the same schema for tests and dictionary tooling.
- `Lemmatizer` normalizes text (punctuation, ligatures, footnote marks, hyphenated line breaks, case) and undoes regular English inflection by suffix rules. Irregular forms are rows of the dictionary: `normalized` is the painted text, `headword` the word it belongs to, so "saw" has a row for *see* (gördü) and one for *saw* (testere). `tools/english.py` and `ChromeExtension/backend.js` follow the same rules, and all three run `Fixtures/lookup-cases.json`.
- `DictionaryService` accepts any `DictionaryStoring`. It tries the whole painted text first, as a word or an expression (`carried out` → `carry out`), and otherwise lists the known words and expressions in it. Results report `matchedTerm`, `lemmaUsed`, `isPhrase` and the entries in display order.

### Highlighting

- `HighlightModels` defines `HighlightColor`, `StrokePoint`, `HighlightStroke` and `FreehandHighlight` (document, page, stroke, bounding box, extracted text, lookup term, Turkish summary, color, timestamp).
- `StrokeWordExtractor` is pure geometry: it resamples a stroke into evenly spaced centerline points and turns overlapping word boxes into a de-duplicated phrase in reading order.
- `HighlightRepository` persists highlights and vocabulary entries as JSON per `documentID` under a configurable base directory (an App Group container on device), and exports the vocabulary as CSV.

### Converter client

`PPTXConverterClient` uploads a `.pptx` as `multipart/form-data` to `POST /convert` and receives PDF bytes. Converted PDFs are cached on disk by a SHA-256 key derived from the file contents and filename, so the same deck opens offline afterwards.

## 2. Offline SQLite EN–TR Dictionary

A read-only SQLite database shipped with the app. Entries are normalized English headwords with Turkish meanings stored as JSON, optional IPA, examples and a frequency rank used to order ambiguous matches. Lookup never requires a network connection.

## 3. PPTX → PDF LibreOffice Converter Service

A small Python service that accepts a presentation upload and runs LibreOffice headless to produce a PDF. It is intentionally stateless: the iPad app owns caching and offline reuse of converted decks. The client contract is `POST /convert` with multipart field `file`.

## 4. Universal iOS & iPadOS App + Floating Toolbar Extensions

All three iOS targets share `HighlightCore` and persist highlights/vocabulary inside the `group.com.poyrazpala.highlight` App Group via `SharedWorkspace`:

- **`Highlight` (Universal iPhone + iPad App):** Primary `GlobalVocabularyHubView` (cross-source search, offline dictionary lookup, flashcard review, CSV export), in-place PDF opening (`.onOpenURL`), and optional local reader.
- **`HighlightSafariExtension` (Safari Web Extension):** Renders a Shadow-DOM edge-docked floating toolbar and freehand `<canvas>` brush on web articles, resolving painted DOM words and querying `SafariWebExtensionHandler` → `DictionaryService` (`en_tr.sqlite`). Safari runs no content scripts in its PDF viewer, so `background.js` sends PDF addresses to `viewer.html`, which renders them with the bundled [PDF.js](https://mozilla.github.io/pdf.js/) and loads the same toolbar script.
- **`HighlightActionExtension` (*"Highlight ile Boya"* Action Extension):** Presents `PDFOverlayReaderView` (with `FloatingHighlighterToolbar` and 1-finger painting + 2-finger pan/zoom) directly over any app from the Share Sheet without importing files into a library.

## 5. Chrome Extension

`tools/build_chrome_extension.py` combines the Safari extension's toolbar, viewer and background script with `ChromeExtension/`. Chrome has no app behind it, so `backend.js` answers the messages that `SafariWebExtensionHandler` answers on iPad: it looks words up in a JSON export of `en_tr.sqlite` and keeps highlights in `chrome.storage.local`.

## Data flow

1. Apple Pencil stroke points are captured on a page.
2. `StrokeWordExtractor` samples the stroke and maps it to word boxes from the text layer.
3. `DictionaryService` resolves the phrase against the offline dictionary.
4. `HighlightRepository` stores the highlight plus a vocabulary entry for the document.
5. Vocabulary review and CSV export read the same repository.

## Design decisions

- **Offline-first:** dictionary lookup is local; the converter is the only networked component and its output is cached.
- **Read-only dictionary:** the shipped database is immutable, which keeps concurrent lookups simple and safe.
- **Value-type models:** everything crossing package boundaries is `Codable`/`Equatable` so it can be persisted or tested cheaply.
- **App Group ready:** repository and cache directories are injected, not hard-coded.
