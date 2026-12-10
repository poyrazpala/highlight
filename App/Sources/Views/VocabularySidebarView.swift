import HighlightCore
import SwiftUI

/// Document-scoped vocabulary panel: search, review, jump to page, delete and CSV export.
struct VocabularySidebarView: View {
    let document: LibraryDocument
    let highlights: [FreehandHighlight]

    var onSelectHighlight: (FreehandHighlight) -> Void = { _ in }
    var onJumpToPage: (Int) -> Void = { _ in }
    var onDeleteHighlight: (FreehandHighlight) -> Void = { _ in }
    var onClose: (() -> Void)? = nil

    var highlightRepository: HighlightRepository? = nil
    @State private var searchText = ""
    @State private var csvText: String?

    private var filteredHighlights: [FreehandHighlight] {
        let sorted = highlights.sorted { lhs, rhs in
            if lhs.pageIndex == rhs.pageIndex {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.pageIndex < rhs.pageIndex
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return sorted }

        return sorted.filter { highlight in
            highlight.extractedText.localizedCaseInsensitiveContains(query)
                || (highlight.lookupTerm?.localizedCaseInsensitiveContains(query) ?? false)
                || (highlight.turkishSummary?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            searchBar

            if filteredHighlights.isEmpty {
                emptyState
            } else {
                highlightList
            }
        }
        .background(.thinMaterial)
        .onAppear(perform: refreshCSV)
        .onChange(of: highlights) { _, _ in
            refreshCSV()
        }
    }

    private func refreshCSV() {
        if let highlightRepository {
            csvText = try? highlightRepository.exportCSV(forDocument: document.id)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Kelime Defteri")
                    .font(.headline)
                Text("\(highlights.count) kayıt · \(document.title)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if let csvText {
                ShareLink(item: csvText) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.body.weight(.semibold))
                        .padding(8)
                        .background(.quaternary, in: Circle())
                }
                .accessibilityLabel("CSV olarak paylaş")
            }

            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Kapat")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Search

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField("Kelime veya anlam ara…", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Aramayı temizle")
            }
        }
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // MARK: - List

    private var highlightList: some View {
        List {
            ForEach(filteredHighlights) { highlight in
                VocabularyRow(
                    highlight: highlight,
                    onSelect: { onSelectHighlight(highlight) },
                    onJumpToPage: { onJumpToPage(highlight.pageIndex) }
                )
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        onDeleteHighlight(highlight)
                    } label: {
                        Label("Sil", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button {
                        onJumpToPage(highlight.pageIndex)
                    } label: {
                        Label("Sayfaya Git", systemImage: "arrow.up.right")
                    }
                    Button(role: .destructive) {
                        onDeleteHighlight(highlight)
                    } label: {
                        Label("Sil", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack {
            Spacer()
            ContentUnavailableView {
                Label(
                    searchText.isEmpty ? "Henüz Kelime Yok" : "Sonuç Yok",
                    systemImage: searchText.isEmpty ? "highlighter" : "magnifyingglass"
                )
            } description: {
                Text(
                    searchText.isEmpty
                        ? "Metnin üzerini boyayarak kelime ekleyin."
                        : "\"\(searchText)\" için kayıt bulunamadı."
                )
            }
            Spacer()
        }
    }
}

// MARK: - Row

private struct VocabularyRow: View {
    let highlight: FreehandHighlight
    let onSelect: () -> Void
    let onJumpToPage: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule()
                .fill(highlight.color.displayColor)
                .frame(width: 5, height: 46)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(highlight.extractedText)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Button(action: onJumpToPage) {
                        Text("s. \(highlight.pageIndex + 1)")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sayfa \(highlight.pageIndex + 1)'e git")
                }

                Text(highlight.turkishSummary ?? "Sözlükte bulunamadı")
                    .font(.subheadline)
                    .foregroundStyle(highlight.turkishSummary == nil ? .secondary : .primary)
                    .lineLimit(2)

                if let lookupTerm = highlight.lookupTerm,
                   lookupTerm.caseInsensitiveCompare(highlight.extractedText) != .orderedSame {
                    Text(lookupTerm)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}
