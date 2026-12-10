import Combine
import Foundation
import HighlightCore

/// App-wide dependencies shared by every SwiftUI screen.
@MainActor
final class AppEnvironment: ObservableObject {
    static let defaultConverterBaseURL = "http://localhost:8080"
    static let converterBaseURLDefaultsKey = "converterBaseURL"

    let dictionaryService: DictionaryService
    let highlightRepository: HighlightRepository
    let libraryStore: DocumentLibraryStore
    let converterCacheDirectory: URL

    /// All highlights collected across Safari Web Extension, Action Extension and PDFs.
    @Published private(set) var allHighlights: [FreehandHighlight] = []

    /// Base URL of the PPTX-to-PDF converter, persisted in `UserDefaults`.
    @Published var converterBaseURL: String {
        didSet {
            defaults.set(converterBaseURL, forKey: Self.converterBaseURLDefaultsKey)
        }
    }

    private let defaults: UserDefaults

    init(
        bundle: Bundle = .main,
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default
    ) {
        self.defaults = defaults
        self.converterBaseURL = defaults.string(forKey: Self.converterBaseURLDefaultsKey)
            ?? Self.defaultConverterBaseURL

        let sharedContainer = SharedWorkspace.containerDirectory(fileManager: fileManager)
        self.libraryStore = DocumentLibraryStore(
            baseDirectory: sharedContainer,
            fileManager: fileManager
        )

        self.highlightRepository = HighlightRepository(
            baseDirectory: SharedWorkspace.highlightsDirectory(fileManager: fileManager)
        )

        let cachesDirectory = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? sharedContainer
        self.converterCacheDirectory = cachesDirectory.appendingPathComponent("PPTXConverter", isDirectory: true)

        self.dictionaryService = SharedWorkspace.makeDictionaryService(
            bundle: bundle,
            fileManager: fileManager
        )

        self.allHighlights = highlightRepository.listAll()
    }

    /// Reloads the cross-surface vocabulary list from the shared App Group repository.
    func reloadAllHighlights() {
        allHighlights = highlightRepository.listAll()
    }

    func recordHighlight(_ highlight: FreehandHighlight) {
        highlightRepository.add(highlight)
        reloadAllHighlights()
    }

    func updateHighlightColor(id: UUID, documentID: String, color: HighlightColor) {
        highlightRepository.updateColor(id: id, documentID: documentID, color: color)
        reloadAllHighlights()
    }

    func removeHighlight(id: UUID, documentID: String) {
        highlightRepository.delete(id: id, documentID: documentID)
        reloadAllHighlights()
    }

    /// A converter client for the current address, or `nil` when the address is invalid.
    func makePPTXConverterClient() -> PPTXConverterClient? {
        guard let baseURL = Self.validConverterURL(from: converterBaseURL) else {
            return nil
        }
        return PPTXConverterClient(baseURL: baseURL, cacheDirectory: converterCacheDirectory)
    }

    static func validConverterURL(from string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }
}
