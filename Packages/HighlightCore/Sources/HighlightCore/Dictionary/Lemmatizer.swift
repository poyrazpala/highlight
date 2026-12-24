import Foundation
import NaturalLanguage

/// Normalizes raw text and expands words into ordered dictionary lookup keys.
public struct Lemmatizer: Sendable {
    public init() {}

    /// Joins hyphenated line breaks, trims outer punctuation, collapses whitespace, lowercases.
    public func normalize(_ raw: String) -> String {
        var text = raw.replacingOccurrences(
            of: "-\\s*\\n\\s*",
            with: "",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: "\\s+",
            with: " ",
            options: .regularExpression
        )
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.trimmingCharacters(in: .punctuationCharacters)
        return text.lowercased()
    }

    /// Ordered, unique lookup keys: normalized word, English lemma, suffix fallbacks.
    public func candidateKeys(for rawWord: String) -> [String] {
        let word = normalize(rawWord)
        guard !word.isEmpty else { return [] }

        var keys = [word]
        if let lemma = englishLemma(for: word) {
            keys.append(normalize(lemma))
        }
        keys.append(contentsOf: fallbackSuffixKeys(for: word))

        var seen = Set<String>()
        return keys.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Base form of an irregular word that is also a headword of its own, e.g. "left" -> "leave".
    /// The suffix rules cannot find these, and stopping at the exact match would hide them.
    public func irregularBase(for rawWord: String) -> String? {
        let word = normalize(rawWord)
        if let base = Self.pastFormsTaggedAsBase[word] { return base }
        guard let lemma = englishLemma(for: word).map(normalize), !lemma.isEmpty, lemma != word,
              !fallbackSuffixKeys(for: word).contains(lemma) else { return nil }
        return lemma
    }

    /// Past forms `NLTagger` returns unchanged when it sees the word without its sentence.
    private static let pastFormsTaggedAsBase = [
        "bit": "bite", "bore": "bear", "bound": "bind", "fell": "fall", "felt": "feel",
        "found": "find", "ground": "grind", "lay": "lie", "rose": "rise", "saw": "see",
        "spoke": "speak", "wound": "wind"
    ]

    private func englishLemma(for word: String) -> String? {
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = word
        let range = word.startIndex..<word.endIndex
        tagger.setLanguage(.english, range: range)

        var lemma: String?
        tagger.enumerateTags(
            in: range,
            unit: .word,
            scheme: .lemma,
            options: [.omitWhitespace, .omitPunctuation]
        ) { tag, _ in
            if let tag {
                lemma = tag.rawValue
            }
            return false
        }
        return lemma
    }

    private func fallbackSuffixKeys(for word: String) -> [String] {
        func stem(_ suffix: String) -> String? {
            guard word.hasSuffix(suffix), word.count > suffix.count else { return nil }
            return String(word.dropLast(suffix.count))
        }

        if let stem = stem("ies") { return [stem + "y"] }
        if let stem = stem("es") { return [stem] }
        if let stem = stem("s"), !word.hasSuffix("ss") { return [stem] }
        if let stem = stem("ied") { return [stem + "y"] }
        if let stem = stem("ed") { return [stem, stem + "e"] }
        if let stem = stem("ing") { return [stem, stem + "e"] }
        if let stem = stem("ly") { return [stem] }
        return []
    }
}
