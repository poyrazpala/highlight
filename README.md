# Highlight

Highlight is an iPadOS reading and study companion for English–Turkish vocabulary. Draw a freehand highlighter stroke over a word or phrase with Apple Pencil; Highlight extracts the covered text, looks it up in an offline dictionary, and keeps a per-document vocabulary list for review.

## System overview

Highlight is made of four parts:

| Part | Type | Responsibility |
| --- | --- | --- |
| **HighlightCore** | Swift Package | Shared models, offline dictionary access, stroke geometry, highlight/vocabulary persistence, converter client. |
| **Offline EN–TR Dictionary** | SQLite database | Read-only English–Turkish dictionary queried by normalized headword with lemmatized fallbacks. |
| **PPTX → PDF Converter Service** | LibreOffice service | Converts uploaded `.pptx` decks to PDF over `POST /convert`; the app caches results for offline reading. |
| **Highlight iPadOS App** | SwiftUI app | Apple Pencil freehand highlighter, word extraction, dictionary popover, vocabulary review, Web-to-PDF capture. |

## Repository layout

```
Packages/HighlightCore/   Swift package with shared logic and XCTest coverage
```

The iPadOS app, converter service and dictionary tooling are added in later milestones.

## Requirements

- Xcode 15 or newer, Swift 5.9+
- iPadOS 17 for the app; macOS 14+ for running package tests
- Python 3.11+ and LibreOffice for the converter service (later milestone)

## Development

```sh
cd Packages/HighlightCore
swift test
```

## Status

Milestone 1: HighlightCore foundation (dictionary, highlighting, persistence and converter client) with XCTest coverage.
