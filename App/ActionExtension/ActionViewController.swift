import HighlightCore
import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// System-wide Action Extension ("Highlight ile Boya"):
/// Opens shared PDFs, web URLs, or selected text directly in an in-place painting overlay
/// over the current app without importing files into a library.
@MainActor
final class ActionViewController: UIViewController {
    private let dictionaryService = SharedWorkspace.makeDictionaryService()
    private let highlightRepository = HighlightRepository(
        baseDirectory: SharedWorkspace.highlightsDirectory()
    )
    private let viewModel = ActionOverlayViewModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let rootView = ActionOverlayRootView(
            viewModel: viewModel,
            dictionaryService: dictionaryService,
            highlightRepository: highlightRepository,
            onDismiss: { [weak self] in
                self?.closeExtension()
            }
        )

        let hosting = UIHostingController(rootView: rootView)
        addChild(hosting)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hosting.didMove(toParent: self)

        Task { @MainActor [weak self] in
            await self?.resolveInputItems()
        }
    }

    private func closeExtension() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }

    // MARK: - Input Resolution

    private func resolveInputItems() async {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let providers = items.flatMap { $0.attachments ?? [] }

        // 1. Direct PDF attachment
        if let pdfProvider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) }) {
            if let loaded = await loadPDF(from: pdfProvider) {
                presentPDF(data: loaded.data, title: loaded.title, sourceURL: nil)
                return
            }
        }

        // 2. Generic file URL that happens to be a PDF
        if let fileProvider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) {
            if let url = await loadURL(from: fileProvider, typeIdentifier: UTType.fileURL.identifier),
               url.pathExtension.lowercased() == "pdf" {
                let didAccess = url.startAccessingSecurityScopedResource()
                defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    presentPDF(
                        data: data,
                        title: url.deletingPathExtension().lastPathComponent,
                        sourceURL: nil
                    )
                    return
                }
            }
        }

        // 3. Shared Web URL (from Chrome, Safari PDF tab, X, Reddit, etc.)
        if let urlProvider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }),
           let sharedURL = await loadURL(from: urlProvider, typeIdentifier: UTType.url.identifier),
           let scheme = sharedURL.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            await loadWebURL(sharedURL)
            return
        }

        // 4. Shared Plain Text (quick lookup + vocabulary save)
        if let textProvider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) }),
           let rawText = await loadText(from: textProvider) {
            let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmed),
               let scheme = url.scheme?.lowercased(),
               (scheme == "http" || scheme == "https"),
               !trimmed.contains(" ") {
                await loadWebURL(url)
                return
            }
            if !trimmed.isEmpty {
                presentQuickTextLookup(trimmed)
                return
            }
        }

        viewModel.state = .failed("Paylaşılan içerikte PDF, web bağlantısı veya metin bulunamadı.")
    }

    private func presentPDF(data: Data, title: String, sourceURL: String?) {
        guard let pdfDoc = PDFDocument(data: data) else {
            viewModel.state = .failed("PDF belgesi okunamadı.")
            return
        }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "PDF Belgesi"
            : title
        let docID = HighlightRepository.pdfFingerprintDocumentID(data: data, fallbackName: cleanTitle)
        viewModel.state = .pdf(
            document: pdfDoc,
            documentID: docID,
            title: cleanTitle,
            sourceURL: sourceURL
        )
    }

    private func loadWebURL(_ url: URL) async {
        viewModel.state = .loading("Sayfa boyama katmanı hazırlanıyor…")
        do {
            // Check if the URL directly serves a PDF
            if url.pathExtension.lowercased() == "pdf" {
                let (data, _) = try await URLSession.shared.data(from: url)
                if PDFDocument(data: data) != nil {
                    presentPDF(
                        data: data,
                        title: url.deletingPathExtension().lastPathComponent,
                        sourceURL: url.absoluteString
                    )
                    return
                }
            }

            let articlePDF = try await WebArticleToPDFConverter().convert(url: url, hostWindow: view.window)
            guard let pdfDoc = PDFDocument(data: articlePDF.data) else {
                viewModel.state = .failed("Makale boyama katmanına dönüştürülemedi.")
                return
            }
            let docID = HighlightRepository.canonicalWebDocumentID(for: url.absoluteString)
            viewModel.state = .pdf(
                document: pdfDoc,
                documentID: docID,
                title: articlePDF.title,
                sourceURL: url.absoluteString
            )
        } catch {
            viewModel.state = .failed(error.localizedDescription)
        }
    }

    private func presentQuickTextLookup(_ text: String) {
        let lookup = try? dictionaryService.lookup(text)
        let summary = DictionaryService.turkishSummary(for: lookup)
        let highlight = FreehandHighlight.selection(
            documentID: "selection:quick-lookup",
            extractedText: text,
            lookupTerm: lookup?.matchedTerm,
            turkishSummary: summary,
            color: .yellow,
            sourceTitle: "Hızlı Seçim"
        )
        highlightRepository.add(highlight)
        viewModel.state = .quickLookup(highlight: highlight, lookup: lookup)
    }

    // MARK: - NSItemProvider Async Loaders

    private func loadPDF(from provider: NSItemProvider) async -> (data: Data, title: String)? {
        let suggested = provider.suggestedName ?? "PDF Belgesi"
        return await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: UTType.pdf.identifier) { data, _ in
                if let data, !data.isEmpty {
                    continuation.resume(returning: (data, suggested))
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func loadURL(from provider: NSItemProvider, typeIdentifier: String) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else if let str = item as? String, let url = URL(string: str) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func loadText(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                if let text = item as? String {
                    continuation.resume(returning: text)
                } else if let data = item as? Data, let text = String(data: data, encoding: .utf8) {
                    continuation.resume(returning: text)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

// MARK: - Overlay View Model & SwiftUI Views

@MainActor
private final class ActionOverlayViewModel: ObservableObject {
    enum State {
        case loading(String)
        case pdf(document: PDFDocument, documentID: String, title: String, sourceURL: String?)
        case quickLookup(highlight: FreehandHighlight, lookup: DictionaryLookupResult?)
        case failed(String)
    }

    @Published var state: State = .loading("İçerik yükleniyor…")
}

private struct ActionOverlayRootView: View {
    @ObservedObject var viewModel: ActionOverlayViewModel
    let dictionaryService: DictionaryService
    let highlightRepository: HighlightRepository
    let onDismiss: () -> Void

    var body: some View {
        switch viewModel.state {
        case .loading(let message):
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("İptal", action: onDismiss)
                    .buttonStyle(.bordered)
                    .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemBackground))

        case .pdf(let document, let documentID, let title, let sourceURL):
            PDFOverlayReaderView(
                pdfDocument: document,
                documentID: documentID,
                documentTitle: title,
                sourceURLString: sourceURL,
                dictionaryService: dictionaryService,
                highlightRepository: highlightRepository,
                onCloseOverlay: onDismiss
            )

        case .quickLookup(let highlight, let lookup):
            ActionQuickLookupSheet(
                initialHighlight: highlight,
                lookupResult: lookup,
                highlightRepository: highlightRepository,
                onDismiss: onDismiss
            )

        case .failed(let error):
            ContentUnavailableView {
                Label("Açılamadı", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Kapat", action: onDismiss)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct ActionQuickLookupSheet: View {
    @State var initialHighlight: FreehandHighlight
    let lookupResult: DictionaryLookupResult?
    let highlightRepository: HighlightRepository
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 14) {
                Spacer(minLength: 0)

                TranslationPopoverView(
                    highlight: initialHighlight,
                    lookupResult: lookupResult,
                    expandsHorizontally: true,
                    onSelectColor: { color in
                        initialHighlight.color = color
                        highlightRepository.updateColor(
                            id: initialHighlight.id,
                            documentID: initialHighlight.documentID,
                            color: color
                        )
                    },
                    onDelete: {
                        highlightRepository.delete(
                            id: initialHighlight.id,
                            documentID: initialHighlight.documentID
                        )
                        onDismiss()
                    },
                    onClose: onDismiss
                )

                Text("Kelime Defteri'ne kaydedildi")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 16)
            }
            .padding(.horizontal, 16)
        }
    }
}
