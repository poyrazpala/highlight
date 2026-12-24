import Foundation
import Testing
import HighlightCore

@Suite("DictionaryService")
struct DictionaryServiceTests {
    private static let entries: [DictionaryEntry] = [
        DictionaryEntry(
            id: 1,
            headword: "analyze",
            normalized: "analyze",
            pos: "verb",
            ipa: "ˈænəlaɪz",
            meanings: ["to examine"],
            examples: ["analyze the data"],
            freqRank: 10
        ),
        DictionaryEntry(id: 2, headword: "study", normalized: "study", pos: "verb", meanings: ["to learn"], freqRank: 20),
        DictionaryEntry(id: 3, headword: "run", normalized: "run", pos: "verb", meanings: ["to move quickly"], freqRank: 5),
        DictionaryEntry(id: 4, headword: "carry out", normalized: "carry out", pos: "phrase", meanings: ["to perform"], freqRank: 30),
        DictionaryEntry(id: 5, headword: "algorithm", normalized: "algorithm", pos: "noun", meanings: ["a procedure"], freqRank: 40),
        DictionaryEntry(id: 6, headword: "carry", normalized: "carry", pos: "verb", meanings: ["to hold"], freqRank: 50),
        DictionaryEntry(id: 7, headword: "scholar", normalized: "scholar", pos: "noun", meanings: ["bilgin"]),
        DictionaryEntry(id: 8, headword: "go", normalized: "go", pos: "verb", meanings: ["gitmek"]),
        DictionaryEntry(id: 9, headword: "go", normalized: "went", pos: "verb", meanings: ["gitti"]),
        DictionaryEntry(id: 10, headword: "see", normalized: "saw", pos: "verb", meanings: ["gördü", "anladı"]),
        DictionaryEntry(id: 11, headword: "saw", normalized: "saw", pos: "noun", meanings: ["testere"]),
        DictionaryEntry(id: 12, headword: "see", normalized: "see", pos: "verb", meanings: ["görmek"])
    ]

    /// Creates a fresh SQLite dictionary in a temp directory and cleans it up afterwards.
    private func withDictionary<T>(_ body: (DictionaryService, URL) throws -> T) throws -> T {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let databaseURL = directory.appendingPathComponent("dictionary.sqlite")
        try SQLiteDictionaryStore.createDatabase(at: databaseURL, entries: Self.entries)
        let service = DictionaryService(store: try SQLiteDictionaryStore(url: databaseURL))
        return try body(service, databaseURL)
    }

    @Test func sqliteStorePerformsExactNormalizedLookup() throws {
        try withDictionary { _, databaseURL in
            let store = try SQLiteDictionaryStore(url: databaseURL)

            let matches = try store.lookup(normalizedTerm: "analyze")
            let misses = try store.lookup(normalizedTerm: "analyzing")
            #expect(matches.map(\.headword) == ["analyze"])
            #expect(misses.isEmpty)
        }
    }

    @Test func exactLookupReturnsEntryWithoutLemma() throws {
        try withDictionary { service, _ in
            let lookup = try service.lookup("analyze")
            let result = try #require(lookup)

            #expect(result.query == "analyze")
            #expect(result.matchedTerm == "analyze")
            #expect(result.lemmaUsed == nil)
            #expect(result.isPhrase == false)
            #expect(result.entries.map(\.headword) == ["analyze"])
            #expect(result.entries.first?.meanings == ["to examine"])
        }
    }

    @Test func lemmatizesInflectedWords() throws {
        try withDictionary { service, _ in
            let analyzedLookup = try service.lookup("analyzed")
            let analyzed = try #require(analyzedLookup)
            #expect(analyzed.matchedTerm == "analyze")
            #expect(analyzed.lemmaUsed == "analyze")

            let studiesLookup = try service.lookup("studies")
            let studies = try #require(studiesLookup)
            #expect(studies.matchedTerm == "study")
            #expect(studies.lemmaUsed == "study")

            let runningLookup = try service.lookup("running")
            let running = try #require(runningLookup)
            #expect(running.matchedTerm == "run")
            #expect(running.lemmaUsed == "run")
        }
    }

    @Test func irregularFormLeadsToItsDictionaryWord() throws {
        try withDictionary { service, _ in
            let went = try #require(try service.lookup("went"))
            #expect(went.matchedTerm == "went")
            #expect(went.lemmaUsed == "go")
            #expect(went.entries.map(\.meanings) == [["gitti"]])
        }
    }

    @Test func irregularPastIsShownBesideItsLookalike() throws {
        try withDictionary { service, _ in
            let saw = try #require(try service.lookup("saw"))
            #expect(saw.matchedTerm == "saw")
            #expect(saw.lemmaUsed == nil)
            #expect(saw.entries.map(\.headword) == ["see", "saw"])
            #expect(DictionaryService.turkishSummary(for: saw) == "gördü, anladı; testere")
        }
    }

    @Test func unknownTextIsListedByItsKnownWords() throws {
        try withDictionary { service, _ in
            let compound = try #require(try service.lookup("self-analyzed"))
            #expect(compound.query == "self-analyzed")
            #expect(compound.matchedTerm == "analyze")

            let several = try #require(try service.lookup("scholars went, foo carried out studies"))
            #expect(several.entries.map(\.normalized) == ["scholar", "went", "carry out", "study"])
            #expect(several.isPhrase == false)
            #expect(DictionaryService.turkishSummary(for: several) == "bilgin; gitti; to perform; to learn")
            #expect(try service.lookup("foo-bar") == nil)
        }
    }

    @Test func multiWordPhraseLookup() throws {
        try withDictionary { service, _ in
            let exactLookup = try service.lookup("carry out")
            let exact = try #require(exactLookup)
            #expect(exact.matchedTerm == "carry out")
            #expect(exact.isPhrase)
            #expect(exact.lemmaUsed == nil)

            let inflectedLookup = try service.lookup("carried out")
            let inflected = try #require(inflectedLookup)
            #expect(inflected.matchedTerm == "carry out")
            #expect(inflected.lemmaUsed == "carry out")
            #expect(inflected.isPhrase)
        }
    }

    @Test func normalizesHyphenatedLineBreakAndPunctuation() throws {
        let lemmatizer = Lemmatizer()

        #expect(lemmatizer.normalize("algo-\nrithm") == "algorithm")
        #expect(lemmatizer.normalize("  \"Hello,\"  ") == "hello")

        try withDictionary { service, _ in
            let lookup = try service.lookup("algo-\nrithm")
            let result = try #require(lookup)
            #expect(result.matchedTerm == "algorithm")
            #expect(result.entries.first?.headword == "algorithm")
        }
    }

    @Test func unknownTermReturnsNil() throws {
        try withDictionary { service, _ in
            let nonexistent = try service.lookup("nonexistent")
            let empty = try service.lookup("")
            #expect(nonexistent == nil)
            #expect(empty == nil)
        }
    }
}
