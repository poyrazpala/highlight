import HighlightCore
import PDFKit
import SwiftUI

/// Universal iPhone + iPad root shell:
/// 1. Kelime Defteri (all words captured from Safari & PDF overlays)
/// 2. Belgeler / Hızlı Boya (optional local & in-place PDF reader)
/// 3. Uzantılar (Safari floating toolbar & Action Extension guide)
struct RootTabView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: Tab = .vocabulary
    @State private var inPlaceSession: InPlacePDFSession?

    enum Tab: Hashable {
        case vocabulary
        case reader
        case extensions
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            GlobalVocabularyHubView()
                .tabItem {
                    Label("Kelime Defteri", systemImage: "character.book.closed.fill")
                }
                .tag(Tab.vocabulary)

            LibraryView()
                .tabItem {
                    Label("Hızlı Okuyucu", systemImage: "highlighter")
                }
                .tag(Tab.reader)

            ExtensionSetupGuideView()
                .tabItem {
                    Label("Yüzen Toolbar", systemImage: "sidebar.right")
                }
                .tag(Tab.extensions)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                env.reloadAllHighlights()
            }
        }
        .onOpenURL { url in
            openExternalFileInPlace(url)
        }
        .fullScreenCover(item: $inPlaceSession) { session in
            PDFOverlayReaderView(
                pdfDocument: session.pdfDocument,
                documentID: session.documentID,
                documentTitle: session.title,
                sourceURLString: nil,
                dictionaryService: env.dictionaryService,
                highlightRepository: env.highlightRepository,
                onHighlightsMutated: { env.reloadAllHighlights() },
                onCloseOverlay: { inPlaceSession = nil }
            )
        }
    }

    /// Opens an external PDF directly in-place with the floating side toolbar without copying it into a library.
    private func openExternalFileInPlace(_ url: URL) {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }

        guard let data = try? Data(contentsOf: url),
              let pdfDoc = PDFDocument(data: data) else {
            return
        }

        let title = url.deletingPathExtension().lastPathComponent
        let docID = HighlightRepository.pdfFingerprintDocumentID(data: data, fallbackName: title)
        inPlaceSession = InPlacePDFSession(
            documentID: docID,
            title: title,
            pdfDocument: pdfDoc
        )
    }
}

private struct InPlacePDFSession: Identifiable {
    let id = UUID()
    let documentID: String
    let title: String
    let pdfDocument: PDFDocument
}
