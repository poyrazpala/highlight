import Foundation

/// Resolves the shared App Group container and offline dictionary across the main app,
/// the Safari Web Extension, and the system-wide Action Extension.
public enum SharedWorkspace {
    public static let appGroupIdentifier = "group.com.poyrazpala.highlight"

    /// Returns the shared App Group directory when available, falling back cleanly
    /// to the current process's Application Support folder in unsigned/test builds.
    public static func containerDirectory(
        appGroupID: String = appGroupIdentifier,
        fileManager: FileManager = .default
    ) -> URL {
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return groupURL
        }
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return appSupport.appendingPathComponent("HighlightShared", isDirectory: true)
    }

    /// Directory where `HighlightRepository` stores per-source highlight JSON files.
    public static func highlightsDirectory(
        appGroupID: String = appGroupIdentifier,
        fileManager: FileManager = .default
    ) -> URL {
        let target = containerDirectory(appGroupID: appGroupID, fileManager: fileManager)
            .appendingPathComponent("Highlights", isDirectory: true)
        migrateLegacyHighlightsIfNeeded(to: target, fileManager: fileManager)
        return target
    }

    /// Creates a `DictionaryService` backed by `en_tr.sqlite` from the shared container or bundle.
    public static func makeDictionaryService(
        bundle: Bundle = .main,
        appGroupID: String = appGroupIdentifier,
        fileManager: FileManager = .default
    ) -> DictionaryService {
        let sharedDictDir = containerDirectory(appGroupID: appGroupID, fileManager: fileManager)
            .appendingPathComponent("Dictionary", isDirectory: true)
        let sharedDB = sharedDictDir.appendingPathComponent("en_tr.sqlite")

        if let bundledURL = bundle.url(forResource: "en_tr", withExtension: "sqlite") {
            // Seed or refresh the shared container copy so extensions without their own copy can use it.
            if !fileManager.fileExists(atPath: sharedDB.path) {
                try? fileManager.createDirectory(at: sharedDictDir, withIntermediateDirectories: true)
                try? fileManager.copyItem(at: bundledURL, to: sharedDB)
            }
            if let store = try? SQLiteDictionaryStore(url: bundledURL) {
                return DictionaryService(store: store)
            }
        }

        if fileManager.fileExists(atPath: sharedDB.path),
           let store = try? SQLiteDictionaryStore(url: sharedDB) {
            return DictionaryService(store: store)
        }

        return DictionaryService(store: FallbackEmptyDictionaryStore())
    }

    private static func migrateLegacyHighlightsIfNeeded(to destination: URL, fileManager: FileManager) {
        guard let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return
        }
        let legacy = appSupport.appendingPathComponent("Highlights", isDirectory: true)
        guard legacy.standardizedFileURL != destination.standardizedFileURL,
              fileManager.fileExists(atPath: legacy.path),
              let files = try? fileManager.contentsOfDirectory(at: legacy, includingPropertiesForKeys: nil) else {
            return
        }

        try? fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        for file in files where file.pathExtension.lowercased() == "json" {
            let destFile = destination.appendingPathComponent(file.lastPathComponent)
            if !fileManager.fileExists(atPath: destFile.path) {
                try? fileManager.copyItem(at: file, to: destFile)
            }
        }
    }
}

private struct FallbackEmptyDictionaryStore: DictionaryStoring {
    func lookup(normalizedTerm: String) -> [DictionaryEntry] { [] }
}
