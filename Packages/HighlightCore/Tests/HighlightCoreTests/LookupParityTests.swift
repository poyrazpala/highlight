import Foundation
import Testing
@testable import HighlightCore

/// The dictionary the app ships, and the cases every implementation of the lookup must pass.
@Suite("Bundled dictionary")
struct LookupParityTests {
    private struct Cases: Decodable {
        struct Lookup: Decodable {
            let text: String
            var headwords: [String]?
            var contains: String?
            var excludes: String?
            var meanings: [String]?
            var lemma: String?
            var phrase: Bool?
            var summary: String?
            var missing: Bool?
        }

        let normalize: [[String]]
        let bases: [Base]
        let lookups: [Lookup]
    }

    /// `["studies", ["study", "studie"]]`
    private struct Base: Decodable {
        let word: String
        let bases: [String]

        init(from decoder: Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            word = try pair.decode(String.self)
            bases = try pair.decode([String].self)
        }
    }

    private static let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static let root = tests.appendingPathComponent("../../../..").standardized

    private static func cases() throws -> Cases {
        let url = tests.appendingPathComponent("Fixtures/lookup-cases.json")
        return try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url))
    }

    private static func service() throws -> DictionaryService {
        let url = root.appendingPathComponent("Resources/en_tr.sqlite")
        return DictionaryService(store: try SQLiteDictionaryStore(url: url))
    }

    @Test func normalizesLikeTheOtherImplementations() throws {
        let lemmatizer = Lemmatizer()
        for row in try Self.cases().normalize {
            #expect(lemmatizer.normalize(row[0]) == row[1], "\(row[0])")
            #expect(lemmatizer.normalizeKeepingHyphens(row[0]) == row[2], "\(row[0])")
        }
    }

    @Test func undoesInflectionLikeTheOtherImplementations() throws {
        for row in try Self.cases().bases {
            #expect(Lemmatizer().bases(of: row.word) == row.bases, "\(row.word)")
        }
    }

    @Test func findsWhatTheOtherImplementationsFind() throws {
        let service = try Self.service()
        for expected in try Self.cases().lookups {
            let text = Comment(rawValue: expected.text)
            let found = try service.lookup(expected.text)
            if expected.missing == true {
                #expect(found == nil, text)
                continue
            }
            let lookup = try #require(found, text)
            var headwords: [String] = []
            for entry in lookup.entries where !headwords.contains(entry.headword.lowercased()) {
                headwords.append(entry.headword.lowercased())
            }
            let meanings = lookup.entries.flatMap(\.meanings)
            if let wanted = expected.headwords { #expect(headwords == wanted, text) }
            if let wanted = expected.contains { #expect(headwords.contains(wanted), text) }
            if let unwanted = expected.excludes { #expect(!headwords.contains(unwanted), text) }
            for wanted in expected.meanings ?? [] { #expect(meanings.contains(wanted), text) }
            if let lemma = expected.lemma { #expect(lookup.lemmaUsed == lemma, text) }
            if let phrase = expected.phrase { #expect(lookup.isPhrase == phrase, text) }
            if let summary = expected.summary { #expect(DictionaryService.turkishSummary(for: lookup) == summary) }
        }
    }

    @Test func knowsEveryCommonWord() throws {
        let service = try Self.service()
        let list = try String(contentsOf: Self.root.appendingPathComponent("tools/common_words.txt"), encoding: .utf8)
        let words = list.split(separator: "\n").filter { !$0.hasPrefix("#") }.flatMap { $0.split(separator: " ") }
        #expect(words.count > 2_000)
        let missing = try words.filter { try service.lookup(String($0))?.entries.first?.meanings.first == nil }
        #expect(missing.isEmpty)
    }
}
