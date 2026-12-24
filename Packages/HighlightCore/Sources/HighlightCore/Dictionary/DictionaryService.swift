import Foundation

/// Resolves painted text to dictionary entries. `ChromeExtension/backend.js` does the same.
public final class DictionaryService: Sendable {
    /// A longer list would make a card nobody reads.
    private static let maxListedWords = 8
    private static let maxPhraseLength = 5

    private let store: any DictionaryStoring
    private let lemmatizer: Lemmatizer

    public init(store: any DictionaryStoring, lemmatizer: Lemmatizer = Lemmatizer()) {
        self.store = store
        self.lemmatizer = lemmatizer
    }

    public func lookup(_ rawText: String) throws -> DictionaryLookupResult? {
        let joined = lemmatizer.normalize(rawText)
        let hyphenated = lemmatizer.normalizeKeepingHyphens(rawText)

        // One word or one expression: "went", "carried out".
        for text in joined == hyphenated ? [joined] : [joined, hyphenated] {
            let words = text.split(separator: " ").map(String.init)
            if let entries = try entries(for: words) {
                return result(query: rawText, text: text, listed: [entries], isPhrase: words.count > 1)
            }
        }

        // Anything else is listed word by word.
        let listed = try listWords(in: hyphenated.split(separator: " ").map(String.init))
        guard !listed.isEmpty else { return nil }
        return result(query: rawText, text: hyphenated, listed: listed, isPhrase: false)
    }

    /// Short Turkish label stored with a highlight: "gördü, anladı; testere".
    public static func turkishSummary(for lookup: DictionaryLookupResult?) -> String? {
        guard let entries = lookup?.entries, let first = entries.first, !first.meanings.isEmpty else { return nil }
        var parts: [String]
        if Set(entries.map(\.normalized)).count > 1 {
            // Several words: the first translation of each.
            var seen = Set<String>()
            parts = entries.filter { seen.insert($0.normalized).inserted }.compactMap(\.meanings.first)
        } else {
            parts = [first.meanings.prefix(2).joined(separator: ", ")]
            for meaning in entries.dropFirst().compactMap(\.meanings.first)
            where parts.count < 3 && !parts.contains(meaning) && !first.meanings.contains(meaning) {
                parts.append(meaning)
            }
        }
        return parts.joined(separator: "; ")
    }

    private func result(
        query: String, text: String, listed: [[DictionaryEntry]], isPhrase: Bool
    ) -> DictionaryLookupResult {
        let single = listed.count == 1
        let entries = single ? listed[0] : listed.flatMap { $0.prefix(2) }
        let term = single ? entries[0].normalized : text
        let isHeadword = entries.contains { lemmatizer.normalize($0.headword) == text }
        return DictionaryLookupResult(
            query: query,
            matchedTerm: term,
            lemmaUsed: single && !isHeadword ? lemmatizer.normalize(entries[0].headword) : nil,
            isPhrase: isPhrase,
            entries: entries
        )
    }

    /// The entries of each word, taking known expressions ("give up") together.
    private func listWords(in words: [String]) throws -> [[DictionaryEntry]] {
        var listed: [[DictionaryEntry]] = []
        var seen = Set<String>()
        func add(_ entries: [DictionaryEntry]) {
            if seen.insert(entries[0].normalized).inserted { listed.append(entries) }
        }

        var index = 0
        while index < words.count, listed.count < Self.maxListedWords {
            let longest = min(Self.maxPhraseLength, words.count - index)
            var length = longest
            while length > 0 {
                if let entries = try entries(for: Array(words[index..<index + length])) {
                    add(entries)
                    break
                }
                length -= 1
            }
            if length == 0 {
                // "AI-generated", "and/or", "hypothesis[12]": look at the parts.
                for part in words[index].split(whereSeparator: { !$0.isLetter && $0 != "'" }) where part.count > 1 {
                    if let entries = try entries(for: [String(part)]) { add(entries) }
                }
            }
            index += max(length, 1)
        }
        let withoutArticles = listed.filter { !["a", "an", "the"].contains($0[0].normalized) }
        return Array((withoutArticles.isEmpty ? listed : withoutArticles).prefix(Self.maxListedWords))
    }

    /// The entries of one word or expression, as it stands or with its inflection undone.
    private func entries(for words: [String]) throws -> [DictionaryEntry]? {
        guard let first = words.first, let last = words.last else { return nil }
        let text = words.joined(separator: " ")

        if let entries = try find([text]) { return entries }
        if words.count == 1 {
            // "co-operate" is listed as "cooperate", "problem-solving" as "problem solving".
            var spellings = text.contains("-")
                ? [text.replacingOccurrences(of: "-", with: ""), text.replacingOccurrences(of: "-", with: " ")]
                : []
            // "naïve" is listed as "naive".
            let unaccented = Self.unaccented(text)
            if unaccented != text { spellings.append(unaccented) }
            return try find(spellings + lemmatizer.bases(of: text))
        }
        let front = words.dropLast().joined(separator: " ")
        let rest = words.dropFirst().joined(separator: " ")
        return try find([words.joined(separator: "-")])
            ?? find(bases(of: first).map { "\($0) \(rest)" })
            ?? find(bases(of: last).map { "\(front) \($0)" })
    }

    private static func unaccented(_ text: String) -> String {
        let letters = text.decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark }
        return String(String.UnicodeScalarView(letters))
    }

    private func find(_ keys: [String]) throws -> [DictionaryEntry]? {
        for key in keys {
            let entries = try store.lookup(normalizedTerm: key)
            if !entries.isEmpty { return entries }
        }
        return nil
    }

    /// "gave" -> "give" by the dictionary's own rows, "carried" -> "carry" by rule.
    private func bases(of word: String) throws -> [String] {
        let headwords = try store.lookup(normalizedTerm: word).map { lemmatizer.normalize($0.headword) }
        var seen: Set = [word]
        return (headwords + lemmatizer.bases(of: word)).filter { seen.insert($0).inserted }
    }
}
