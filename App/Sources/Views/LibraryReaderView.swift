import PDFKit
import SwiftUI

/// Main-app wrapper opening a `LibraryDocument` with the shared `PDFOverlayReaderView`.
struct ReaderView: View {
    let document: LibraryDocument

    @EnvironmentObject private var env: AppEnvironment

    @State private var pdfDocument: PDFDocument?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let pdfDocument {
                PDFOverlayReaderView(
                    pdfDocument: pdfDocument,
                    documentID: document.id,
                    documentTitle: document.title,
                    sourceURLString: document.sourceURLString,
                    dictionaryService: env.dictionaryService,
                    highlightRepository: env.highlightRepository,
                    onHighlightsMutated: { env.reloadAllHighlights() }
                )
            } else if let loadError {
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
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadDocumentIfNeeded)
    }

    private func loadDocumentIfNeeded() {
        guard pdfDocument == nil else { return }

        let url = env.libraryStore.pdfURL(for: document)
        guard let loaded = PDFDocument(url: url) else {
            loadError = "\(url.lastPathComponent) okunamadı."
            return
        }
        pdfDocument = loaded
    }
}
