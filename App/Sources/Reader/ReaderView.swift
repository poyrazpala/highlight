import HighlightCore
import PDFKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Reusable PDF painting workspace shared by both the main app and the Share-Sheet Action Extension.
/// Features an edge-docked floating highlighter toolbar, freehand painting + 2-finger zoom/scroll,
/// offline EN → TR translation card, and document vocabulary drawer.
struct PDFOverlayReaderView: View {
    let pdfDocument: PDFDocument
    let documentID: String
    let documentTitle: String
    let sourceURLString: String?
    let dictionaryService: DictionaryService
    let highlightRepository: HighlightRepository
    var onHighlightsMutated: () -> Void = {}
    var onCloseOverlay: (() -> Void)? = nil

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var highlights: [FreehandHighlight] = []
    @State private var activeColor: HighlightColor = .yellow
    @State private var allowFingerDrawing: Bool = {
        #if canImport(UIKit)
        return UIDevice.current.userInterfaceIdiom == .phone
        #else
        return true
        #endif
    }()
    @State private var isShowingVocabulary = false
    @State private var currentPageIndex = 0
    @State private var selectedHighlight: FreehandHighlight?
    @State private var selectedLookup: DictionaryLookupResult?
    @State private var popoverAnchor: CGRect?

    private var isCompact: Bool {
        horizontalSizeClass == .compact
    }

    private var sidebarDocumentStub: LibraryDocument {
        LibraryDocument(
            id: documentID,
            title: documentTitle,
            sourceKind: .pdf,
            sourceURLString: sourceURLString,
            pdfFilename: ""
        )
    }

    var body: some View {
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
            .ignoresSafeArea(edges: onCloseOverlay != nil ? .bottom : [])

            // Edge-docked floating side highlighter toolbar
            FloatingHighlighterToolbar(
                activeColor: $activeColor,
                isPaintingEnabled: $allowFingerDrawing,
                vocabularyCount: highlights.count,
                currentPage: currentPageIndex,
                pageCount: pdfDocument.pageCount,
                onToggleVocabulary: { isShowingVocabulary.toggle() },
                onCloseOverlay: onCloseOverlay
            )

            // Translation card: bottom-docked on iPhone, anchored next to word on iPad
            if let selectedHighlight {
                if isCompact {
                    VStack {
                        Spacer(minLength: 0)
                        TranslationPopoverView(
                            highlight: selectedHighlight,
                            lookupResult: selectedLookup,
                            expandsHorizontally: true,
                            onSelectColor: { color in
                                updateColor(color, for: selectedHighlight)
                            },
                            onDelete: {
                                deleteHighlight(selectedHighlight)
                            },
                            onClose: dismissPopover
                        )
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                } else {
                    GeometryReader { proxy in
                        TranslationPopoverView(
                            highlight: selectedHighlight,
                            lookupResult: selectedLookup,
                            expandsHorizontally: false,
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
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: selectedHighlight?.id)
        .sheet(isPresented: Binding(
            get: { isCompact && isShowingVocabulary },
            set: { if !$0 { isShowingVocabulary = false } }
        )) {
            VocabularySidebarView(
                document: sidebarDocumentStub,
                highlights: highlights,
                onSelectHighlight: { item in
                    isShowingVocabulary = false
                    selectHighlightFromSidebar(item)
                },
                onJumpToPage: { page in
                    isShowingVocabulary = false
                    jumpToPage(page)
                },
                onDeleteHighlight: deleteHighlight,
                onClose: { isShowingVocabulary = false },
                highlightRepository: highlightRepository
            )
            .presentationDetents([.medium, .large])
        }
        .inspector(isPresented: Binding(
            get: { !isCompact && isShowingVocabulary },
            set: { if !$0 { isShowingVocabulary = false } }
        )) {
            VocabularySidebarView(
                document: sidebarDocumentStub,
                highlights: highlights,
                onSelectHighlight: selectHighlightFromSidebar,
                onJumpToPage: jumpToPage,
                onDeleteHighlight: deleteHighlight,
                highlightRepository: highlightRepository
            )
            .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
        }
        .onAppear {
            highlights = highlightRepository.list(forDocument: documentID)
        }
    }

    // MARK: - Drawing & Dictionary

    private func handleCompleteStroke(
        pageIndex: Int,
        stroke: HighlightStroke,
        phrase: String?,
        anchorRect: CGRect
    ) {
        guard let phrase = phrase?.trimmingCharacters(in: .whitespacesAndNewlines),
              !phrase.isEmpty else {
            dismissPopover()
            return
        }

        let lookup = try? dictionaryService.lookup(phrase)
        let summary = DictionaryService.turkishSummary(for: lookup)

        let highlight = FreehandHighlight(
            documentID: documentID,
            pageIndex: pageIndex,
            stroke: stroke,
            extractedText: phrase,
            lookupTerm: lookup?.matchedTerm,
            turkishSummary: summary,
            color: activeColor,
            sourceTitle: documentTitle,
            sourceURL: sourceURLString
        )

        highlightRepository.add(highlight)
        highlights.append(highlight)
        onHighlightsMutated()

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

    private func selectHighlightFromSidebar(_ highlight: FreehandHighlight) {
        currentPageIndex = highlight.pageIndex
        selectedHighlight = highlight
        selectedLookup = lookupResult(for: highlight)
        popoverAnchor = nil
    }

    private func jumpToPage(_ pageIndex: Int) {
        let lastIndex = max(pdfDocument.pageCount - 1, 0)
        currentPageIndex = min(max(pageIndex, 0), lastIndex)
        dismissPopover()
    }

    private func updateColor(_ color: HighlightColor, for highlight: FreehandHighlight) {
        guard let index = highlights.firstIndex(where: { $0.id == highlight.id }) else { return }

        highlights[index].color = color
        highlightRepository.updateColor(
            id: highlight.id,
            documentID: documentID,
            color: color
        )
        onHighlightsMutated()

        if var selected = selectedHighlight, selected.id == highlight.id {
            selected.color = color
            selectedHighlight = selected
        }
    }

    private func deleteHighlight(_ highlight: FreehandHighlight) {
        highlightRepository.delete(id: highlight.id, documentID: documentID)
        highlights.removeAll { $0.id == highlight.id }
        onHighlightsMutated()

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
        return try? dictionaryService.lookup(term)
    }

    private func popoverPosition(anchor: CGRect?, in size: CGSize) -> CGPoint {
        let popoverWidth: CGFloat = 300
        let estimatedHeight: CGFloat = 260

        guard let anchor, !anchor.isEmpty else {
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
