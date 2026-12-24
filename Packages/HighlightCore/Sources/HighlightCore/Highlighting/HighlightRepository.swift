import CryptoKit
import Foundation

/// Persists highlights as one JSON file per document.
///
/// Changes are serialized between tasks with an `NSLock` and between the app and its extensions
/// with a lock file. Mutating calls return whether the change was saved. A file that cannot be read
/// is never overwritten, and one that cannot be understood is set aside first.
public final class HighlightRepository: Sendable {
    public let baseDirectory: URL
    private let lock = NSLock()

    public init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory
    }

    // MARK: - Queries

    public func list(forDocument documentID: String) -> [FreehandHighlight] {
        lock.lock()
        defer { lock.unlock() }
        return load(documentID: documentID).sorted { $0.createdAt < $1.createdAt }
    }

    public func list(forDocument documentID: String, pageIndex: Int) -> [FreehandHighlight] {
        list(forDocument: documentID).filter { $0.pageIndex == pageIndex }
    }

    /// Returns all highlights persisted across every document, web page and extension session, newest first.
    public func listAll() -> [FreehandHighlight] {
        lock.lock()
        defer { lock.unlock() }
        return loadAllUnlocked().sorted { $0.createdAt > $1.createdAt }
    }

    /// Produces a stable document identifier for a web page URL (ignoring URL fragments).
    public static func canonicalWebDocumentID(for urlString: String) -> String {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if var components = URLComponents(string: trimmed) {
            components.fragment = nil
            if let normalized = components.string, !normalized.isEmpty {
                return "web:\(normalized)"
            }
        }
        return "web:\(trimmed)"
    }

    /// Produces a fast, deterministic document identifier for an external PDF opened in-place via Action Extension.
    public static func pdfFingerprintDocumentID(data: Data, fallbackName: String = "document") -> String {
        guard !data.isEmpty else {
            return "pdf:\(fallbackName)"
        }
        var hasher = SHA256()
        var countLE = UInt64(data.count).littleEndian
        withUnsafeBytes(of: &countLE) { hasher.update(bufferPointer: $0) }
        let sampleSize = 65_536
        if data.count <= sampleSize * 2 {
            hasher.update(data: data)
        } else {
            hasher.update(data: data.prefix(sampleSize))
            hasher.update(data: data.suffix(sampleSize))
        }
        let hex = hasher.finalize().map { String(format: "%02x", Int($0)) }.joined()
        return "pdf:\(hex)"
    }

    // MARK: - Mutations

    @discardableResult
    public func add(_ highlight: FreehandHighlight) -> Bool {
        change(documentID: highlight.documentID) { highlights in
            if let index = highlights.firstIndex(where: { $0.id == highlight.id }) {
                highlights[index] = highlight
            } else {
                highlights.append(highlight)
            }
        }
    }

    @discardableResult
    public func delete(id: UUID, documentID: String) -> Bool {
        change(documentID: documentID) { $0.removeAll { $0.id == id } }
    }

    @discardableResult
    public func updateColor(id: UUID, documentID: String, color: HighlightColor) -> Bool {
        change(documentID: documentID) { highlights in
            guard let index = highlights.firstIndex(where: { $0.id == id }) else { return }
            highlights[index].color = color
        }
    }

    private func change(documentID: String, _ body: (inout [FreehandHighlight]) -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        do {
            try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            return try withLockFile {
                let stored = try read(fileURL(for: documentID))
                var highlights = stored.highlights
                body(&highlights)
                guard highlights != stored.highlights else { return true }
                if stored.isDamaged { try setAside(fileURL(for: documentID)) }
                try save(highlights, documentID: documentID)
                return true
            }
        } catch {
            return false
        }
    }

    /// Keeps the other processes out while a file is read, changed and written back.
    private func withLockFile<T>(_ body: () throws -> T) throws -> T {
        let descriptor = open(baseDirectory.appendingPathComponent(".lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        // Closing the file releases the lock, also when the process ends.
        defer { close(descriptor) }
        while flock(descriptor, LOCK_EX) != 0 {
            guard errno == EINTR else { throw CocoaError(.fileLocking) }
        }
        return try body()
    }

    // MARK: - Export

    public func exportCSV(forDocument documentID: String) throws -> String {
        lock.lock()
        defer { lock.unlock() }

        let highlights = try read(fileURL(for: documentID)).highlights
            .sorted { ($0.pageIndex, $0.createdAt) < ($1.pageIndex, $1.createdAt) }
        let formatter = ISO8601DateFormatter()

        var rows = ["page,extracted_text,lookup_term,turkish_summary,color,created_at"]
        for highlight in highlights {
            let fields = [
                String(highlight.pageIndex),
                highlight.extractedText,
                highlight.lookupTerm ?? "",
                highlight.turkishSummary ?? "",
                highlight.color.rawValue,
                formatter.string(from: highlight.createdAt)
            ]
            rows.append(fields.map(Self.csvField).joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    /// Exports all highlights across web pages, PDFs and quick lookups as CSV.
    public func exportAllCSV() throws -> String {
        lock.lock()
        defer { lock.unlock() }

        let highlights = loadAllUnlocked().sorted { $0.createdAt > $1.createdAt }
        let formatter = ISO8601DateFormatter()

        var rows = ["source_title,source_url,page,extracted_text,lookup_term,turkish_summary,color,created_at"]
        for highlight in highlights {
            let fields = [
                highlight.sourceTitle ?? "",
                highlight.sourceURL ?? "",
                String(highlight.pageIndex),
                highlight.extractedText,
                highlight.lookupTerm ?? "",
                highlight.turkishSummary ?? "",
                highlight.color.rawValue,
                formatter.string(from: highlight.createdAt)
            ]
            rows.append(fields.map(Self.csvField).joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    // MARK: - Storage

    private func fileURL(for documentID: String) -> URL {
        let digest = SHA256.hash(data: Data(documentID.utf8))
        let name = digest.map { String(format: "%02x", Int($0)) }.joined()
        return baseDirectory.appendingPathComponent(name).appendingPathExtension("json")
    }

    private func load(documentID: String) -> [FreehandHighlight] {
        (try? read(fileURL(for: documentID)).highlights) ?? []
    }

    private func loadAllUnlocked() -> [FreehandHighlight] {
        let files = try? FileManager.default.contentsOfDirectory(
            at: baseDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        return (files ?? [])
            .filter { $0.pathExtension.lowercased() == "json" }
            .flatMap { (try? read($0).highlights) ?? [] }
    }

    /// An entry this version cannot decode, such as a colour added later, does not hide the others.
    private struct Entry: Decodable {
        let highlight: FreehandHighlight?

        init(from decoder: Decoder) throws {
            highlight = try? FreehandHighlight(from: decoder)
        }
    }

    /// Throws when there is a file that cannot be read; the caller must not write over it then.
    private func read(_ url: URL) throws -> (highlights: [FreehandHighlight], isDamaged: Bool) {
        guard FileManager.default.fileExists(atPath: url.path) else { return ([], false) }

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let entries = try? decoder.decode([Entry].self, from: data) else { return ([], true) }
        let highlights = entries.compactMap(\.highlight)
        return (highlights, highlights.count < entries.count)
    }

    /// Keeps a copy of a file that is about to be written without what could not be decoded.
    private func setAside(_ url: URL) throws {
        let copy = url.deletingPathExtension()
            .appendingPathExtension("\(UUID().uuidString.prefix(8)).damaged")
        try FileManager.default.copyItem(at: url, to: copy)
    }

    private func save(_ highlights: [FreehandHighlight], documentID: String) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(highlights).write(to: fileURL(for: documentID), options: .atomic)
    }

    private static func csvField(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else {
            return value
        }
        return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}
