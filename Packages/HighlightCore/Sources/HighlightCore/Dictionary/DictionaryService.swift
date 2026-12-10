import Foundation

/// Resolves raw text to dictionary entries, handling multi-word phrases and lemmatization.
public final class DictionaryService: Sendable {
    private let store: any DictionaryStoring
    private let lemmatizer: Lemmatizer

    public init(store: any DictionaryStoring, lemmatizer: Lemmatizer = Lemmatizer()) {
        self.store = store
        self.lemmatizer = lemmatizer
    }

    public func lookup(_ rawText: String) throws -> DictionaryLookupResult? {
        let normalized = lemmatizer.normalize(rawText)
        let words = normalized.split(separator: " ").map(String.init)
        guard let first = words.first else { return nil }

        if words.count == 1 {
            return try lookupWord(first, query: rawText)
        }
        return try lookupPhrase(words, query: rawText)
    }

    /// Short two-sense Turkish summary stored alongside a highlight.
    public static func turkishSummary(for lookup: DictionaryLookupResult?) -> String? {
        guard let entry = lookup?.entries.first, !entry.meanings.isEmpty else { return nil }
        return entry.meanings.prefix(2).joined(separator: ", ")
    }

    private func lookupPhrase(_ words: [String], query: String) throws -> DictionaryLookupResult? {
        let phrase = words.joined(separator: " ")

        // 1. The full normalized phrase, e.g. "carry out".
        let phraseEntries = try store.lookup(normalizedTerm: phrase)
        if !phraseEntries.isEmpty {
            return DictionaryLookupResult(
                query: query,
                matchedTerm: phrase,
                lemmaUsed: nil,
                isPhrase: true,
                entries: phraseEntries
            )
        }

        // 2. Lemmatized first word plus the rest, e.g. "carried out" -> "carry out".
        if let first = words.first {
            let rest = words.dropFirst().joined(separator: " ")
            for key in lemmatizer.candidateKeys(for: first).dropFirst() where key != first {
                let candidate = rest.isEmpty ? key : "\(key) \(rest)"
                let entries = try store.lookup(normalizedTerm: candidate)
                if !entries.isEmpty {
                    return DictionaryLookupResult(
                        query: query,
                        matchedTerm: candidate,
                        lemmaUsed: key,
                        isPhrase: true,
                        entries: entries
                    )
                }
            }
        }

        // 3. Fall back to single-word lookups, in order.
        for word in words {
            if let result = try lookupWord(word, query: query) {
                return result
            }
        }
        return nil
    }

    private func lookupWord(_ word: String, query: String) throws -> DictionaryLookupResult? {
        for key in lemmatizer.candidateKeys(for: word) {
            let entries = try store.lookup(normalizedTerm: key)
            if !entries.isEmpty {
                return DictionaryLookupResult(
                    query: query,
                    matchedTerm: key,
                    lemmaUsed: key == word ? nil : key,
                    isPhrase: false,
                    entries: entries
                )
            }
        }
        return nil
    }
}
