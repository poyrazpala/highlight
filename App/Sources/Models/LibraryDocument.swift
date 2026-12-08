import Combine
import Foundation

/// Where an imported library document came from.
enum SourceKind: String, Codable, CaseIterable, Hashable, Sendable {
    case pdf
    case pptx
    case webArticle

    /// Short label shown in the library UI.
    var displayName: String {
        switch self {
        case .pdf:
            return "PDF"
        case .pptx:
            return "PPTX"
        case .webArticle:
            return "Web"
        }
    }

    /// SF Symbol representing the source.
    var systemImage: String {
        switch self {
        case .pdf:
            return "doc.richtext"
        case .pptx:
            return "rectangle.on.rectangle"
        case .webArticle:
            return "safari"
        }
    }
}

/// A document imported into the library, together with the PDF used for reading.
struct LibraryDocument: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var title: String
    var sourceKind: SourceKind
    var sourceURLString: String?
    var pdfFilename: String
    var addedAt: Date

    init(
        id: String = UUID().uuidString,
        title: String,
        sourceKind: SourceKind,
        sourceURLString: String? = nil,
        pdfFilename: String,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.sourceKind = sourceKind
        self.sourceURLString = sourceURLString
        self.pdfFilename = pdfFilename
        self.addedAt = addedAt
    }
}

/// Persists the library index and owns the PDF copies stored in Documents/Library.
@MainActor
final class DocumentLibraryStore: ObservableObject {
    @Published private(set) var documents: [LibraryDocument] = []

    let libraryDirectory: URL

    private let indexURL: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(baseDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager

        let documentsDirectory = baseDirectory
            ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let libraryDirectory = documentsDirectory.appendingPathComponent("Library", isDirectory: true)
        self.libraryDirectory = libraryDirectory
        self.indexURL = libraryDirectory.appendingPathComponent("library.json")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder

        loadIndex()
    }

    // MARK: - Queries

    func pdfURL(for document: LibraryDocument) -> URL {
        libraryDirectory.appendingPathComponent(document.pdfFilename)
    }

    // MARK: - Imports

    /// Copies a PDF into the library and records it in the index.
    @discardableResult
    func importPDF(
        from sourceURL: URL,
        title: String? = nil,
        sourceKind: SourceKind,
        sourceURLString: String? = nil
    ) throws -> LibraryDocument {
        try createLibraryDirectoryIfNeeded()

        let filename = "\(UUID().uuidString.lowercased()).pdf"
        let destination = libraryDirectory.appendingPathComponent(filename)
        try fileManager.copyItem(at: sourceURL, to: destination)

        do {
            return try registerDocument(
                title: title ?? sourceURL.deletingPathExtension().lastPathComponent,
                sourceKind: sourceKind,
                sourceURLString: sourceURLString,
                pdfFilename: filename
            )
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    /// Writes PDF data into the library and records it in the index.
    @discardableResult
    func savePDF(
        data: Data,
        title: String,
        sourceKind: SourceKind,
        sourceURLString: String? = nil
    ) throws -> LibraryDocument {
        try createLibraryDirectoryIfNeeded()

        let filename = "\(UUID().uuidString.lowercased()).pdf"
        let destination = libraryDirectory.appendingPathComponent(filename)
        try data.write(to: destination, options: .atomic)

        do {
            return try registerDocument(
                title: title,
                sourceKind: sourceKind,
                sourceURLString: sourceURLString,
                pdfFilename: filename
            )
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    // MARK: - Deletion

    func delete(_ document: LibraryDocument) {
        documents.removeAll { $0.id == document.id }
        try? fileManager.removeItem(at: pdfURL(for: document))
        try? persistIndex()
    }

    // MARK: - Index

    private func registerDocument(
        title: String,
        sourceKind: SourceKind,
        sourceURLString: String?,
        pdfFilename: String
    ) throws -> LibraryDocument {
        let document = LibraryDocument(
            title: title,
            sourceKind: sourceKind,
            sourceURLString: sourceURLString,
            pdfFilename: pdfFilename
        )
        documents.insert(document, at: 0)

        do {
            try persistIndex()
        } catch {
            documents.removeAll { $0.id == document.id }
            throw error
        }
        return document
    }

    private func loadIndex() {
        try? createLibraryDirectoryIfNeeded()
        guard let data = try? Data(contentsOf: indexURL),
              let stored = try? decoder.decode([LibraryDocument].self, from: data) else {
            return
        }

        documents = stored
            .filter { fileManager.fileExists(atPath: pdfURL(for: $0).path) }
            .sorted { $0.addedAt > $1.addedAt }
    }

    private func persistIndex() throws {
        try createLibraryDirectoryIfNeeded()
        let data = try encoder.encode(documents)
        try data.write(to: indexURL, options: .atomic)
    }

    private func createLibraryDirectoryIfNeeded() throws {
        try fileManager.createDirectory(at: libraryDirectory, withIntermediateDirectories: true)
    }
}
