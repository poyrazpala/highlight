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

        let documentsDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.libraryStore = DocumentLibraryStore(
            baseDirectory: documentsDirectory,
            fileManager: fileManager
        )

        let applicationSupportDirectory = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? documentsDirectory
        self.highlightRepository = HighlightRepository(
            baseDirectory: applicationSupportDirectory.appendingPathComponent("Highlights", isDirectory: true)
        )

        let cachesDirectory = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? documentsDirectory
        self.converterCacheDirectory = cachesDirectory.appendingPathComponent("PPTXConverter", isDirectory: true)

        self.dictionaryService = Self.makeDictionaryService(bundle: bundle)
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

    private static func makeDictionaryService(bundle: Bundle) -> DictionaryService {
        guard let url = bundle.url(forResource: "en_tr", withExtension: "sqlite") else {
            assertionFailure("en_tr.sqlite is missing from the app bundle.")
            return DictionaryService(store: EmptyDictionaryStore())
        }

        do {
            return DictionaryService(store: try SQLiteDictionaryStore(url: url))
        } catch {
            assertionFailure("Could not open en_tr.sqlite: \(error)")
            return DictionaryService(store: EmptyDictionaryStore())
        }
    }
}

/// Keeps the app usable (without definitions) if the bundled dictionary is unavailable.
private struct EmptyDictionaryStore: DictionaryStoring {
    func lookup(normalizedTerm: String) -> [DictionaryEntry] { [] }
}
