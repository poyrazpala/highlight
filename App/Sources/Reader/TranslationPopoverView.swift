import HighlightCore
import SwiftUI

/// Compact EN → TR translation card shown next to a highlighted stroke or docked on iPhone.
struct TranslationPopoverView: View {
    let highlight: FreehandHighlight
    let lookupResult: DictionaryLookupResult?
    var expandsHorizontally = false

    var onSelectColor: (HighlightColor) -> Void
    var onDelete: () -> Void
    var onClose: () -> Void

    private var ipa: String? {
        lookupResult?.entries.compactMap(\.ipa).first
    }

    private var posGroups: [POSGroup] {
        guard let entries = lookupResult?.entries, !entries.isEmpty else { return [] }

        return Dictionary(grouping: entries, by: { $0.pos })
            .map { POSGroup(pos: $0.key, entries: $0.value.sorted { $0.id < $1.id }) }
            .sorted { lhs, rhs in
                let left = Self.posOrder(lhs.pos)
                let right = Self.posOrder(rhs.pos)
                if left == right { return lhs.pos < rhs.pos }
                return left < right
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if let lookupResult = lookupResult, !lookupResult.entries.isEmpty {
                meta(for: lookupResult)
                Divider()
                meanings
            } else {
                emptyState
            }

            Divider()
            footer
        }
        .padding(14)
        .frame(maxWidth: expandsHorizontally ? 460 : 300, alignment: .leading)
        .frame(width: expandsHorizontally ? nil : 300, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(highlight.extractedText)
                    .font(.headline)
                    .lineLimit(2)
                Text("EN → TR")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Kapat")
        }
    }

    private func meta(for result: DictionaryLookupResult) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(result.matchedTerm)
                    .font(.subheadline.weight(.medium))

                if result.isPhrase {
                    Text("phrase")
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
            }

            if let lemma = result.lemmaUsed {
                Text("kök: \(lemma)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let ipa {
                Text("/\(ipa.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var meanings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(posGroups) { group in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(posLabel(group.pos).uppercased())
                            .font(.caption2.weight(.bold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)

                        ForEach(group.entries) { entry in
                            ForEach(entry.meanings.indices, id: \.self) { index in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("•")
                                        .foregroundStyle(.secondary)
                                    Text(entry.meanings[index])
                                        .font(.subheadline)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 200)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("Sözlükte bulunamadı", systemImage: "book.closed")
                .font(.subheadline.weight(.medium))
            Text("Bu kelime çevrimdışı sözlükte yok. Vurgu yine de kaydedildi.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private var footer: some View {
        HStack(spacing: 9) {
            ForEach(HighlightColor.allCases, id: \.self) { color in
                Button {
                    onSelectColor(color)
                } label: {
                    Circle()
                        .fill(color.displayColor)
                        .frame(width: 22, height: 22)
                        .overlay {
                            Circle()
                                .strokeBorder(.primary, lineWidth: highlight.color == color ? 2 : 0)
                        }
                        .overlay {
                            if highlight.color == color {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.black.opacity(0.55))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.localizedLabel)
            }

            Spacer(minLength: 0)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .padding(6)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Vurguyu sil")
        }
    }

    // MARK: - Helpers

    private struct POSGroup: Identifiable {
        let pos: String
        let entries: [DictionaryEntry]
        var id: String { pos }
    }

    private static func posOrder(_ pos: String) -> Int {
        switch pos.lowercased() {
        case "noun", "n": return 0
        case "verb", "v": return 1
        case "adjective", "adj": return 2
        case "adverb", "adv": return 3
        case "preposition", "prep": return 4
        case "pronoun", "pron": return 5
        case "conjunction", "conj": return 6
        case "phrase": return 7
        default: return 8
        }
    }

    private func posLabel(_ pos: String) -> String {
        switch pos.lowercased() {
        case "n": return "noun"
        case "v": return "verb"
        case "adj": return "adjective"
        case "adv": return "adverb"
        case "prep": return "preposition"
        case "pron": return "pronoun"
        case "conj": return "conjunction"
        default: return pos
        }
    }
}

extension HighlightColor {
    /// The SwiftUI color used by the reader chrome.
    var displayColor: Color {
        let components = self.rgb
        return Color(
            red: components.red,
            green: components.green,
            blue: components.blue
        )
    }
}
