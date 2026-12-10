import HighlightCore
import SwiftUI
import UniformTypeIdentifiers

/// iPad library: imports documents, captures web articles, and opens the reader.
@MainActor
struct LibraryView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var libraryStore: DocumentLibraryStore

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var layout: LibraryLayout = .grid
    @State private var isShowingFileImporter = false
    @State private var isShowingWebImport = false
    @State private var isShowingConverterSettings = false
    @State private var isImporting = false
    @State private var errorMessage: String?
    @State private var documentPendingDeletion: LibraryDocument?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Library")
                .toolbar { toolbarContent }
                .fileImporter(
                    isPresented: $isShowingFileImporter,
                    allowedContentTypes: importableContentTypes,
                    allowsMultipleSelection: false
                ) { result in
                    handleFileImport(result)
                }
                .sheet(isPresented: $isShowingWebImport) {
                    WebArticleImportSheet()
                        .environmentObject(libraryStore)
                }
                .sheet(isPresented: $isShowingConverterSettings) {
                    ConverterSettingsSheet()
                        .environmentObject(environment)
                }
                .navigationDestination(for: LibraryDocument.self) { document in
                    // ReaderView is added in Part B.
                    ReaderView(document: document)
                }
                .overlay {
                    if isImporting {
                        importingOverlay
                    }
                }
                .alert(
                    "Import Failed",
                    isPresented: Binding(
                        get: { errorMessage != nil },
                        set: { isPresented in
                            if !isPresented { errorMessage = nil }
                        }
                    )
                ) {
                    Button("OK", role: .cancel) { errorMessage = nil }
                } message: {
                    Text(errorMessage ?? "Unknown error")
                }
                .confirmationDialog(
                    "Delete Document?",
                    isPresented: Binding(
                        get: { documentPendingDeletion != nil },
                        set: { isPresented in
                            if !isPresented { documentPendingDeletion = nil }
                        }
                    ),
                    titleVisibility: .visible,
                    presenting: documentPendingDeletion
                ) { document in
                    Button("Delete", role: .destructive) {
                        libraryStore.delete(document)
                        documentPendingDeletion = nil
                    }
                    Button("Cancel", role: .cancel) {
                        documentPendingDeletion = nil
                    }
                } message: { document in
                    Text("\"\(document.title)\" will be removed from the library.")
                }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if libraryStore.documents.isEmpty {
            emptyState
        } else {
            switch layout {
            case .grid:
                gridContent
            case .list:
                listContent
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Documents", systemImage: "books.vertical")
        } description: {
            Text("Import a PDF or PPTX, or capture a web article to start reading.")
        } actions: {
            Button("Import Document") {
                isShowingFileImporter = true
            }
            .buttonStyle(.borderedProminent)

            Button("Import Web Article") {
                isShowingWebImport = true
            }
        }
    }

    private var gridContent: some View {
        let minWidth: CGFloat = horizontalSizeClass == .compact ? 155 : 200
        let spacing: CGFloat = horizontalSizeClass == .compact ? 12 : 20
        return ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: minWidth, maximum: 300), spacing: spacing)],
                spacing: spacing
            ) {
                ForEach(libraryStore.documents) { document in
                    NavigationLink(value: document) {
                        DocumentCard(document: document)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            documentPendingDeletion = document
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(horizontalSizeClass == .compact ? 12 : 20)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var listContent: some View {
        List {
            ForEach(libraryStore.documents) { document in
                NavigationLink(value: document) {
                    DocumentRow(document: document)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        documentPendingDeletion = document
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Picker("Layout", selection: $layout) {
                Image(systemName: "square.grid.2x2").tag(LibraryLayout.grid)
                Image(systemName: "list.bullet").tag(LibraryLayout.list)
            }
            .pickerStyle(.segmented)
            .frame(width: 110)
        }

        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                isShowingWebImport = true
            } label: {
                Label("Import Web Article", systemImage: "safari")
            }

            Button {
                isShowingFileImporter = true
            } label: {
                Label("Import Document", systemImage: "plus")
            }

            Menu {
                Button {
                    isShowingConverterSettings = true
                } label: {
                    Label("Converter Address", systemImage: "server.rack")
                }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
        }
    }

    private var importingOverlay: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
            Text("Converting PPTX to PDF…")
                .font(.headline)
            Text("This can take a few seconds.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(radius: 12, y: 6)
    }

    // MARK: - Imports

    private var importableContentTypes: [UTType] {
        var types: [UTType] = [.pdf, .presentation]
        if let pptx = UTType("org.openxmlformats.presentationml.presentation"), !types.contains(pptx) {
            types.append(pptx)
        }
        return types
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            errorMessage = error.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            importDocument(at: url)
        }
    }

    private func importDocument(at url: URL) {
        if url.pathExtension.lowercased() == "pptx" {
            importPPTX(at: url)
        } else {
            importPDF(at: url)
        }
    }

    private func importPDF(at url: URL) {
        do {
            try libraryStore.importPDF(
                from: url,
                title: url.deletingPathExtension().lastPathComponent,
                sourceKind: .pdf
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func importPPTX(at url: URL) {
        guard let converter = environment.makePPTXConverterClient() else {
            errorMessage = "The converter address is invalid. Check it in Converter Settings."
            return
        }

        isImporting = true
        Task { @MainActor in
            defer { isImporting = false }

            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess { url.stopAccessingSecurityScopedResource() }
            }

            do {
                let pdfURL = try await converter.convertPPTX(at: url)
                try libraryStore.importPDF(
                    from: pdfURL,
                    title: url.deletingPathExtension().lastPathComponent,
                    sourceKind: .pptx
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Layout

private enum LibraryLayout: String, CaseIterable, Hashable {
    case grid
    case list
}

// MARK: - Cards

private struct DocumentCard: View {
    let document: LibraryDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.quaternary)
                Image(systemName: document.sourceKind.systemImage)
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(.tint)
            }
            .frame(height: 150)

            Text(document.title)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 6) {
                Text(document.sourceKind.displayName)
                Text("·")
                Text(document.addedAt, style: .date)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct DocumentRow: View {
    let document: LibraryDocument

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: document.sourceKind.systemImage)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 34, height: 34)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(document.title)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(document.sourceKind.displayName)
                    Text("·")
                    Text(document.addedAt, style: .date)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Web import

private struct WebArticleImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var libraryStore: DocumentLibraryStore

    @State private var urlString = ""
    @State private var isConverting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://example.com/article", text: $urlString)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.URL)
                } header: {
                    Text("Article URL")
                } footer: {
                    Text("The readable article is extracted, cleaned up, and saved as a PDF in your library.")
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        importArticle()
                    } label: {
                        HStack {
                            Spacer()
                            if isConverting {
                                ProgressView()
                                    .padding(.trailing, 6)
                                Text("Capturing…")
                            } else {
                                Text("Capture Article")
                            }
                            Spacer()
                        }
                    }
                    .disabled(isConverting || parsedURL == nil)
                }
            }
            .navigationTitle("Import Web Article")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .interactiveDismissDisabled(isConverting)
        }
        .presentationDetents([.medium, .large])
    }

    private var parsedURL: URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }

    private func importArticle() {
        guard let url = parsedURL else {
            errorMessage = "Enter a valid http(s) article URL."
            return
        }

        errorMessage = nil
        isConverting = true

        Task { @MainActor in
            defer { isConverting = false }

            do {
                let pdf = try await WebArticleToPDFConverter().convert(url: url)
                try libraryStore.savePDF(
                    data: pdf.data,
                    title: pdf.title,
                    sourceKind: .webArticle,
                    sourceURLString: url.absoluteString
                )
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Converter settings

private struct ConverterSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var environment: AppEnvironment

    @State private var converterURL = ""
    @State private var validationMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://localhost:8080", text: $converterURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Converter Base URL")
                } footer: {
                    Text("Used for PPTX imports. The service must expose POST /convert.")
                }

                if let validationMessage {
                    Section {
                        Label(validationMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                } else if let url = AppEnvironment.validConverterURL(from: converterURL) {
                    Section("Endpoint") {
                        Text(url.appendingPathComponent("convert").absoluteString)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Converter Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
            .onAppear {
                converterURL = environment.converterBaseURL
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        let trimmed = converterURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AppEnvironment.validConverterURL(from: trimmed) != nil else {
            validationMessage = "Enter a valid http(s) URL, for example http://localhost:8080."
            return
        }
        environment.converterBaseURL = trimmed
        dismiss()
    }
}
