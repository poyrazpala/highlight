import HighlightCore
import SwiftUI

/// Central vocabulary hub displaying all words painted across Safari, Action Extension overlays, and PDFs.
struct GlobalVocabularyHubView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.openURL) private var openURL

    @State private var searchText = ""
    @State private var selectedFilter: SourceFilter = .all
    @State private var selectedColorFilter: HighlightColor?
    @State private var activeHighlight: FreehandHighlight?
    @State private var isShowingFlashcards = false
    @State private var csvText: String?

    enum SourceFilter: String, CaseIterable, Identifiable {
        case all = "Tümü"
        case web = "Safari"
        case pdf = "PDF"

        var id: String { rawValue }
    }

    private var filteredHighlights: [FreehandHighlight] {
        env.allHighlights.filter { item in
            switch selectedFilter {
            case .all:
                break
            case .web:
                if !item.documentID.hasPrefix("web:") && item.sourceURL == nil { return false }
            case .pdf:
                if item.documentID.hasPrefix("web:") || item.documentID.hasPrefix("selection:") { return false }
            }

            if let selectedColorFilter, item.color != selectedColorFilter {
                return false
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return true }
            return item.extractedText.localizedCaseInsensitiveContains(q)
                || (item.lookupTerm?.localizedCaseInsensitiveContains(q) ?? false)
                || (item.turkishSummary?.localizedCaseInsensitiveContains(q) ?? false)
                || (item.sourceTitle?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    /// Direct offline dictionary lookup when searching a word not yet saved.
    private var liveDictionaryMatch: DictionaryLookupResult? {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        return try? env.dictionaryService.lookup(q)
    }

    var body: some View {
        NavigationStack {
            Group {
                if env.allHighlights.isEmpty && searchText.isEmpty {
                    emptyState
                } else {
                    vocabularyList
                }
            }
            .navigationTitle("Kelime Defteri")
            .searchable(text: $searchText, prompt: "Kelime, anlam veya çevrimdışı sözlükte ara…")
            .toolbar { toolbarContent }
            .sheet(item: $activeHighlight) { item in
                HighlightDetailSheet(
                    highlight: item,
                    lookupResult: try? env.dictionaryService.lookup(item.lookupTerm ?? item.extractedText),
                    onUpdateColor: { newColor in
                        env.updateHighlightColor(id: item.id, documentID: item.documentID, color: newColor)
                        if var updated = activeHighlight {
                            updated.color = newColor
                            activeHighlight = updated
                        }
                    },
                    onDelete: {
                        env.removeHighlight(id: item.id, documentID: item.documentID)
                        activeHighlight = nil
                    },
                    onOpenSourceURL: { url in
                        openURL(url)
                    }
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $isShowingFlashcards) {
                FlashcardReviewSheet(highlights: filteredHighlights.isEmpty ? env.allHighlights : filteredHighlights)
            }
            .onAppear {
                env.reloadAllHighlights()
                refreshCSV()
            }
            .onChange(of: env.allHighlights) { _, _ in
                refreshCSV()
            }
        }
    }

    private func refreshCSV() {
        csvText = try? env.highlightRepository.exportAllCSV()
    }

    // MARK: - Views

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SourceFilter.allCases) { filter in
                    Button {
                        selectedFilter = filter
                    } label: {
                        Text(filter.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                selectedFilter == filter
                                    ? AnyShapeStyle(Color.accentColor)
                                    : AnyShapeStyle(.quaternary),
                                in: Capsule()
                            )
                            .foregroundStyle(selectedFilter == filter ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }

                Divider()
                    .frame(height: 18)

                ForEach(HighlightColor.allCases, id: \.self) { color in
                    Button {
                        selectedColorFilter = (selectedColorFilter == color) ? nil : color
                    } label: {
                        Circle()
                            .fill(color.displayColor)
                            .frame(width: 20, height: 20)
                            .overlay {
                                Circle()
                                    .strokeBorder(.primary, lineWidth: selectedColorFilter == color ? 2 : 0)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(color.localizedLabel)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }

    private var vocabularyList: some View {
        VStack(spacing: 0) {
            filterBar

            List {
                if let liveMatch = liveDictionaryMatch,
                   !liveMatch.entries.isEmpty,
                   !filteredHighlights.contains(where: {
                       $0.extractedText.caseInsensitiveCompare(searchText.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
                   }) {
                    Section("Çevrimdışı Sözlük Sonucu") {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(liveMatch.matchedTerm)
                                    .font(.headline)
                                Text(DictionaryService.turkishSummary(for: liveMatch) ?? "")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                saveManualLookup(liveMatch)
                            } label: {
                                Label("Ekle", systemImage: "plus.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                }

                Section("\(filteredHighlights.count) Kayıt") {
                    ForEach(filteredHighlights) { item in
                        Button {
                            activeHighlight = item
                        } label: {
                            GlobalVocabularyRow(highlight: item)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                env.removeHighlight(id: item.id, documentID: item.documentID)
                            } label: {
                                Label("Sil", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Kelime Defteri Boş", systemImage: "highlighter")
        } description: {
            Text("Safari'de yandan yüzen toolbar ile makaleleri boyayın veya herhangi bir PDF'te Paylaş → Highlight ile Boya'yı açın. Boyadığınız tüm kelimeler burada birikir.")
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if !env.allHighlights.isEmpty {
                Button {
                    isShowingFlashcards = true
                } label: {
                    Label("Kartlarla Tekrar", systemImage: "rectangle.stack.fill")
                }
            }

            if let csvText, !env.allHighlights.isEmpty {
                ShareLink(item: csvText) {
                    Label("CSV Paylaş", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    private func saveManualLookup(_ match: DictionaryLookupResult) {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let highlight = FreehandHighlight.selection(
            documentID: "selection:dictionary-search",
            extractedText: query,
            lookupTerm: match.matchedTerm,
            turkishSummary: DictionaryService.turkishSummary(for: match),
            color: .yellow,
            sourceTitle: "Sözlük Araması"
        )
        env.recordHighlight(highlight)
    }
}

// MARK: - Row & Detail Sheet

private struct GlobalVocabularyRow: View {
    let highlight: FreehandHighlight

    private var sourceIcon: String {
        if highlight.documentID.hasPrefix("web:") || highlight.sourceURL != nil {
            return "safari"
        }
        if highlight.documentID.hasPrefix("selection:") {
            return "text.magnifyingglass"
        }
        return "doc.richtext"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Capsule()
                .fill(highlight.color.displayColor)
                .frame(width: 5, height: 48)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(highlight.extractedText)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: sourceIcon)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(highlight.turkishSummary ?? "Sözlükte bulunamadı")
                    .font(.subheadline)
                    .foregroundStyle(highlight.turkishSummary == nil ? .secondary : .primary)
                    .lineLimit(2)

                if let sourceTitle = highlight.sourceTitle, !sourceTitle.isEmpty {
                    Text(sourceTitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct HighlightDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let highlight: FreehandHighlight
    let lookupResult: DictionaryLookupResult?
    var onUpdateColor: (HighlightColor) -> Void
    var onDelete: () -> Void
    var onOpenSourceURL: (URL) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TranslationPopoverView(
                        highlight: highlight,
                        lookupResult: lookupResult,
                        expandsHorizontally: true,
                        onSelectColor: onUpdateColor,
                        onDelete: onDelete,
                        onClose: { dismiss() }
                    )

                    if let urlString = highlight.sourceURL,
                       let url = URL(string: urlString) {
                        Button {
                            onOpenSourceURL(url)
                        } label: {
                            Label(highlight.sourceTitle ?? url.host ?? "Kaynağı Safari'de Aç", systemImage: "safari")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(16)
            }
            .navigationTitle("Kelime Detayı")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Flashcards Review Mode

private struct FlashcardReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let highlights: [FreehandHighlight]

    @State private var index = 0
    @State private var isRevealed = false

    private var current: FreehandHighlight? {
        guard !highlights.isEmpty else { return nil }
        return highlights[index % highlights.count]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let current {
                    Text("\(index + 1) / \(highlights.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            isRevealed.toggle()
                        }
                    } label: {
                        VStack(spacing: 16) {
                            Capsule()
                                .fill(current.color.displayColor)
                                .frame(width: 48, height: 6)

                            Text(current.extractedText)
                                .font(.title.bold())
                                .multilineTextAlignment(.center)

                            if isRevealed {
                                Divider()
                                Text(current.turkishSummary ?? "Sözlük anlamı kayıtlı değil")
                                    .font(.title3)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.center)
                            } else {
                                Text("Anlamı görmek için dokun")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(28)
                        .frame(maxWidth: 420, minHeight: 240)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 16) {
                        Button {
                            isRevealed = false
                            index = (index - 1 + highlights.count) % highlights.count
                        } label: {
                            Label("Önceki", systemImage: "chevron.left")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            isRevealed = false
                            index = (index + 1) % highlights.count
                        } label: {
                            Label("Sonraki", systemImage: "chevron.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: 420)
                }
            }
            .padding(20)
            .navigationTitle("Kartlarla Tekrar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
            }
        }
    }
}
