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
        if let match = try resolve(phrase) {
            return DictionaryLookupResult(
                query: query,
                matchedTerm: match.term,
                lemmaUsed: match.term == phrase ? nil : match.term,
                isPhrase: true,
                entries: match.entries
            )
        }

        // 2. Lemmatized first word plus the rest, e.g. "carried out" -> "carry out".
        if let first = words.first {
            let rest = words.dropFirst().joined(separator: " ")
            for key in lemmatizer.candidateKeys(for: first).dropFirst() where key != first {
                let candidate = rest.isEmpty ? key : "\(key) \(rest)"
                if let match = try resolve(candidate) {
                    return DictionaryLookupResult(
                        query: query,
                        matchedTerm: match.term,
                        lemmaUsed: key,
                        isPhrase: true,
                        entries: match.entries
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
            guard let match = try resolve(key) else { continue }
            var entries = match.entries
            // "saw" is a tool, but in a sentence it is usually "see": show both.
            if match.term == word,
               let base = lemmatizer.irregularBase(for: word),
               let baseMatch = try resolve(base) {
                entries += baseMatch.entries
            }
            return DictionaryLookupResult(
                query: query,
                matchedTerm: match.term,
                lemmaUsed: match.term == word ? nil : match.term,
                isPhrase: false,
                entries: entries
            )
        }

        // "AI-generated" is no headword; English compounds carry their meaning in the last part.
        let parts = word.split(separator: "-").map(String.init)
        guard parts.count > 1 else { return nil }
        for part in parts.reversed() {
            if let result = try lookupWord(part, query: query) { return result }
        }
        return nil
    }

    // MARK: - Inflection notes

    /// Looks up `term`, following entries that only name an inflection ("çoğul çekimi: scholar")
    /// to the word they point at, since such a note is not a translation.
    private func resolve(_ term: String) throws -> (term: String, entries: [DictionaryEntry])? {
        let entries = try store.lookup(normalizedTerm: term)
        let translations = Self.translations(in: entries)
        if !translations.isEmpty { return (term, translations) }

        for base in entries.flatMap(\.meanings).compactMap(Self.inflectionBase(in:)) where base != term {
            let baseEntries = Self.translations(in: try store.lookup(normalizedTerm: base))
            if !baseEntries.isEmpty { return (base, baseEntries) }
        }
        return nil
    }

    private static func translations(in entries: [DictionaryEntry]) -> [DictionaryEntry] {
        entries.compactMap { entry in
            let meanings = entry.meanings.filter { inflectionBase(in: $0) == nil }
            guard !meanings.isEmpty else { return nil }
            return DictionaryEntry(
                id: entry.id,
                headword: entry.headword,
                normalized: entry.normalized,
                pos: entry.pos,
                ipa: entry.ipa,
                meanings: meanings,
                examples: entry.examples,
                freqRank: entry.freqRank
            )
        }
    }

    /// The word an inflection note refers to, or `nil` for an ordinary translation.
    static func inflectionBase(in meaning: String) -> String? {
        let patterns = [
            // "çoğul çekimi: scholar"
            "^[^:]*çekimi: (.+)$",
            // "go fiilinin basit geçmiş zaman kipi.", "to die fiilinin geniş zaman ... hâli."
            "^(?:to )?([a-z][a-z' -]*?)(?: \\([^)]*\\))? (?:fiilinin|eyleminin) .*(?:kipi|hali|hâli|çekimi)\\.?(?: \\(.*\\))?$"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: meaning, range: NSRange(meaning.startIndex..., in: meaning)),
                  let range = Range(match.range(at: 1), in: meaning) else { continue }
            return meaning[range].lowercased()
        }
        return nil
    }
}
