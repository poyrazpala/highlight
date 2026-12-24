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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            Divider()

            if let entries = lookupResult?.entries, !entries.isEmpty {
                meanings(of: entries)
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

    /// Every reading of the word, as a printed dictionary lists them.
    private func meanings(of entries: [DictionaryEntry]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        heading(of: entry)
                        Text(entry.meanings.joined(separator: ", "))
                            .font(.subheadline)
                            .environment(\.locale, Locale(identifier: "tr"))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 200)
    }

    /// "isim /sɔː/" for the painted word itself, "fiil /sɔː/ · see" for a form of another word.
    private func heading(of entry: DictionaryEntry) -> some View {
        let painted = highlight.extractedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = Text(entry.turkishPartOfSpeech ?? "").italic()
        let sound = Text(entry.ipa.map { " /\($0.trimmingCharacters(in: CharacterSet(charactersIn: "/[]")))/" } ?? "")
        let word = Text(entry.headword).fontWeight(.semibold).foregroundStyle(.primary)

        let line: Text
        if entry.headword.caseInsensitiveCompare(painted) == .orderedSame {
            line = label + sound
        } else if entry.headword.lowercased() == entry.normalized {
            line = label + Text(" · ") + word + sound
        } else {
            line = label + sound + Text(" · ") + word
        }
        return line.font(.caption).foregroundStyle(.secondary)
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
