import Foundation

/// A dictionary entry for one sense group of a headword.
public struct DictionaryEntry: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public let headword: String
    public let normalized: String
    public let pos: String
    public let ipa: String?
    public let meanings: [String]
    public let examples: [String]
    public let freqRank: Int

    public init(
        id: Int,
        headword: String,
        normalized: String,
        pos: String,
        ipa: String? = nil,
        meanings: [String] = [],
        examples: [String] = [],
        freqRank: Int = 999_999
    ) {
        self.id = id
        self.headword = headword
        self.normalized = normalized
        self.pos = pos
        self.ipa = ipa
        self.meanings = meanings
        self.examples = examples
        self.freqRank = freqRank
    }
}

/// The outcome of resolving arbitrary text against the dictionary.
public struct DictionaryLookupResult: Codable, Equatable, Sendable {
    /// The text as supplied by the caller.
    public let query: String
    /// The normalized term that actually matched.
    public let matchedTerm: String
    /// The lemma form used to match, when lemmatization was involved.
    public let lemmaUsed: String?
    /// Whether the match was a multi-word phrase.
    public let isPhrase: Bool
    public let entries: [DictionaryEntry]

    public init(
        query: String,
        matchedTerm: String,
        lemmaUsed: String? = nil,
        isPhrase: Bool,
        entries: [DictionaryEntry]
    ) {
        self.query = query
        self.matchedTerm = matchedTerm
        self.lemmaUsed = lemmaUsed
        self.isPhrase = isPhrase
        self.entries = entries
    }
}
