import HighlightCore
import PDFKit
import SwiftUI

/// The iPad reader: PDF canvas, Pencil highlighter, dictionary popover and vocabulary sidebar.
struct ReaderView: View {
    let document: LibraryDocument

    @EnvironmentObject private var env: AppEnvironment

    @State private var pdfDocument: PDFDocument?
    @State private var highlights: [FreehandHighlight] = []
    @State private var activeColor: HighlightColor = .yellow
    @State private var allowFingerDrawing = false
    @State private var isShowingVocabulary = false
    @State private var currentPageIndex = 0
    @State private var selectedHighlight: FreehandHighlight?
    @State private var selectedLookup: DictionaryLookupResult?
    @State private var popoverAnchor: CGRect?
    @State private var loadError: String?

    var body: some View {
        content
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .inspector(isPresented: $isShowingVocabulary) {
                VocabularySidebarView(
                    document: document,
                    highlights: highlights,
                    onSelectHighlight: selectHighlightFromSidebar,
                    onJumpToPage: jumpToPage,
                    onDeleteHighlight: deleteHighlight
                )
                .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
            }
            .onAppear {
                loadDocumentIfNeeded()
            }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if let pdfDocument = pdfDocument {
            ZStack(alignment: .topLeading) {
                PDFHighlightCanvasView(
                    document: pdfDocument,
                    highlights: highlights,
                    activeColor: activeColor,
                    allowFingerDrawing: allowFingerDrawing,
                    currentPageIndex: $currentPageIndex,
                    onCompleteStroke: handleCompleteStroke,
                    onSelectExistingHighlight: handleSelectExistingHighlight,
                    onStrokeBegan: dismissPopover,
                    onScrollOrZoom: dismissPopover
                )

                if let selectedHighlight = selectedHighlight {
                    GeometryReader { proxy in
                        TranslationPopoverView(
                            highlight: selectedHighlight,
                            lookupResult: selectedLookup,
                            onSelectColor: { color in
                                updateColor(color, for: selectedHighlight)
                            },
                            onDelete: {
                                deleteHighlight(selectedHighlight)
                            },
                            onClose: dismissPopover
                        )
                        .position(popoverPosition(anchor: popoverAnchor, in: proxy.size))
                    }
                }
            }
        } else if let loadError = loadError {
            ContentUnavailableView(
                "PDF Açılamadı",
                systemImage: "doc.questionmark",
                description: Text(loadError)
            )
        } else {
            ProgressView("PDF yükleniyor…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            HStack(spacing: 6) {
                ForEach(HighlightColor.allCases, id: \.self) { color in
                    Button {
                        activeColor = color
                    } label: {
                        Capsule()
                            .fill(color.displayColor)
                            .frame(width: 26, height: 18)
                            .overlay {
                                Capsule()
                                    .strokeBorder(
                                        Color.primary,
                                        lineWidth: activeColor == color ? 2 : 0
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(color.localizedLabel)
                }
            }

            Toggle(isOn: $allowFingerDrawing) {
                Label("Parmakla Boyama", systemImage: "hand.draw")
            }
            .toggleStyle(.button)

            Button {
                isShowingVocabulary.toggle()
            } label: {
                Label("Kelime Defteri", systemImage: "sidebar.right")
            }

            Text("\(currentPageIndex + 1) / \(pdfDocument?.pageCount ?? 0)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Loading

    private func loadDocumentIfNeeded() {
        guard pdfDocument == nil else { return }

        let url = env.libraryStore.pdfURL(for: document)
        guard let loaded = PDFDocument(url: url) else {
            loadError = "\(url.lastPathComponent) okunamadı."
            return
        }

        pdfDocument = loaded
        highlights = env.highlightRepository.list(forDocument: document.id)
        currentPageIndex = 0
    }

    // MARK: - Drawing

    private func handleCompleteStroke(
        pageIndex: Int,
        stroke: HighlightStroke,
        phrase: String?,
        anchorRect: CGRect
    ) {
        guard let phrase = phrase,
              !phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            dismissPopover()
            return
        }

        let lookup = try? env.dictionaryService.lookup(phrase)
        let summary: String? = {
            guard let entry = lookup?.entries.first, !entry.meanings.isEmpty else { return nil }
            return entry.meanings.prefix(2).joined(separator: ", ")
        }()

        let highlight = FreehandHighlight(
            documentID: document.id,
            pageIndex: pageIndex,
            stroke: stroke,
            extractedText: phrase,
            lookupTerm: lookup?.matchedTerm,
            turkishSummary: summary,
            color: activeColor
        )

        env.highlightRepository.add(highlight)
        highlights.append(highlight)
        selectedHighlight = highlight
        selectedLookup = lookup
        popoverAnchor = anchorRect
    }

    private func handleSelectExistingHighlight(
        _ highlight: FreehandHighlight,
        anchorRect: CGRect
    ) {
        selectedHighlight = highlight
        selectedLookup = lookupResult(for: highlight)
        popoverAnchor = anchorRect
    }

    // MARK: - Highlight actions

    private func selectHighlightFromSidebar(_ highlight: FreehandHighlight) {
        currentPageIndex = highlight.pageIndex
        selectedHighlight = highlight
        selectedLookup = lookupResult(for: highlight)
        popoverAnchor = nil
    }

    private func jumpToPage(_ pageIndex: Int) {
        let lastIndex = max((pdfDocument?.pageCount ?? 1) - 1, 0)
        currentPageIndex = min(max(pageIndex, 0), lastIndex)
        dismissPopover()
    }

    private func updateColor(_ color: HighlightColor, for highlight: FreehandHighlight) {
        guard let index = highlights.firstIndex(where: { $0.id == highlight.id }) else { return }

        highlights[index].color = color
        env.highlightRepository.updateColor(
            id: highlight.id,
            documentID: document.id,
            color: color
        )

        if var selected = selectedHighlight, selected.id == highlight.id {
            selected.color = color
            selectedHighlight = selected
        }
    }

    private func deleteHighlight(_ highlight: FreehandHighlight) {
        env.highlightRepository.delete(id: highlight.id, documentID: document.id)
        highlights.removeAll { $0.id == highlight.id }

        if selectedHighlight?.id == highlight.id {
            dismissPopover()
        }
    }

    private func dismissPopover() {
        selectedHighlight = nil
        selectedLookup = nil
        popoverAnchor = nil
    }

    private func lookupResult(for highlight: FreehandHighlight) -> DictionaryLookupResult? {
        let term = highlight.lookupTerm ?? highlight.extractedText
        guard !term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return try? env.dictionaryService.lookup(term)
    }

    // MARK: - Popover placement

    private func popoverPosition(anchor: CGRect?, in size: CGSize) -> CGPoint {
        let popoverWidth: CGFloat = 300
        let estimatedHeight: CGFloat = 260

        guard let anchor = anchor, !anchor.isEmpty else {
            return CGPoint(
                x: size.width / 2,
                y: min(estimatedHeight / 2 + 16, size.height / 2)
            )
        }

        let halfWidth = popoverWidth / 2
        let x = min(
            max(anchor.midX, halfWidth + 8),
            max(size.width - halfWidth - 8, halfWidth + 8)
        )

        let aboveTop = anchor.minY - estimatedHeight - 12
        let belowTop = anchor.maxY + 12
        let top = aboveTop >= 8 ? aboveTop : belowTop
        let y = min(
            max(top + estimatedHeight / 2, estimatedHeight / 2 + 8),
            max(size.height - estimatedHeight / 2 - 8, estimatedHeight / 2 + 8)
        )

        return CGPoint(x: x, y: y)
    }
}
