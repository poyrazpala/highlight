import Foundation

/// Normalizes painted text and undoes regular English inflection.
///
/// Irregular forms ("saw", "children") have rows of their own in the dictionary. Its builder adds
/// them by these same rules, so `tools/english.py` and `ChromeExtension/backend.js` must match.
public struct Lemmatizer: Sendable {
    public init() {}

    /// The key text is looked up by: one case, one kind of apostrophe, hyphen and space, no
    /// punctuation around it. A word hyphenated across lines is joined again.
    public func normalize(_ raw: String) -> String {
        normalize(raw, lineBreakHyphen: "")
    }

    /// Like `normalize`, for a hyphen that was not only there for the line break: "well-\nknown".
    func normalizeKeepingHyphens(_ raw: String) -> String {
        normalize(raw, lineBreakHyphen: "-")
    }

    private func normalize(_ raw: String, lineBreakHyphen: String) -> String {
        var text = raw
        for (pattern, replacement) in [
            // Footnote marks, which compatibility mapping would turn into ordinary digits.
            ("[\\u00B9\\u00B2\\u00B3\\u2070-\\u2079]+", ""),
            // Soft hyphens and zero-width characters.
            ("[\\u00AD\\u200B-\\u200D\\u2060\\uFEFF]+", "")
        ] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        // Ligatures: "ﬁ" -> "fi".
        text = text.precomposedStringWithCompatibilityMapping
        for (pattern, replacement) in [
            ("[\\u2018\\u2019\\u02BC\\u0060\\u00B4]", "'"),
            ("[\\u2010-\\u2013]", "-"),
            ("[\\u2014\\u2015]", " "),
            ("-[^\\S\\n]*\\n\\s*", lineBreakHyphen),
            ("\\s+", " "),
            ("^[^\\p{L}\\p{N}]+|[^\\p{L}\\p{N}]+$", "")
        ] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return text.lowercased()
    }

    /// Words `word` may be a regular inflection of, most likely first: "studies" -> study, studie.
    public func bases(of word: String) -> [String] {
        func stem(_ suffix: String) -> String? {
            guard word.hasSuffix(suffix), word.count > suffix.count + 1 else { return nil }
            return String(word.dropLast(suffix.count))
        }
        // "stopped" -> "stop", "running" -> "run"
        func withE(_ base: String) -> [String] {
            let doubled = base.range(of: "([b-df-hj-np-tv-z])\\1$", options: .regularExpression) != nil
            return [base, base + "e"] + (doubled ? [String(base.dropLast())] : [])
        }

        if let base = stem("'s") { return [base] }
        if let base = stem("ies") { return [base + "y", base + "ie"] }
        if let base = stem("ied") { return [base + "y", base + "ie"] }
        if let base = stem("es") { return [base + "e", base] }
        if !word.hasSuffix("ss"), let base = stem("s") { return [base] }
        if let base = stem("ing") { return withE(base) }
        if let base = stem("ed") { return withE(base) }
        if let base = stem("iest") { return [base + "y"] }
        if let base = stem("ier") { return [base + "y"] }
        if let base = stem("est") { return withE(base) }
        if let base = stem("er") { return withE(base) }
        if let base = stem("ily") { return [base + "y"] }
        if let base = stem("ly") { return [base, base + "le"] }
        return []
    }
}
