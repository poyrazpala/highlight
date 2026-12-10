import CryptoKit
import Foundation

/// Persists highlights as one JSON file per document.
///
/// All file access is serialized with an `NSLock`, so the class is safe to
/// share across tasks. Mutating calls are best effort: a disk failure does not
/// crash the caller, and `exportCSV` is available when errors must surface.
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

    public func add(_ highlight: FreehandHighlight) {
        lock.lock()
        defer { lock.unlock() }

        var highlights = load(documentID: highlight.documentID)
        if let index = highlights.firstIndex(where: { $0.id == highlight.id }) {
            highlights[index] = highlight
        } else {
            highlights.append(highlight)
        }
        try? save(highlights, documentID: highlight.documentID)
    }

    public func delete(id: UUID, documentID: String) {
        lock.lock()
        defer { lock.unlock() }

        var highlights = load(documentID: documentID)
        guard highlights.contains(where: { $0.id == id }) else { return }
        highlights.removeAll { $0.id == id }
        try? save(highlights, documentID: documentID)
    }

    public func updateColor(id: UUID, documentID: String, color: HighlightColor) {
        lock.lock()
        defer { lock.unlock() }

        var highlights = load(documentID: documentID)
        guard let index = highlights.firstIndex(where: { $0.id == id }) else { return }
        highlights[index].color = color
        try? save(highlights, documentID: documentID)
    }

    // MARK: - Export

    public func exportCSV(forDocument documentID: String) throws -> String {
        lock.lock()
        defer { lock.unlock() }

        let highlights = try loadThrowing(documentID: documentID)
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
        (try? loadThrowing(documentID: documentID)) ?? []
    }

    private func loadAllUnlocked() -> [FreehandHighlight] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: baseDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var all: [FreehandHighlight] = []
        for file in files where file.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: file),
                  let items = try? decoder.decode([FreehandHighlight].self, from: data) else {
                continue
            }
            all.append(contentsOf: items)
        }
        return all
    }

    private func loadThrowing(documentID: String) throws -> [FreehandHighlight] {
        let url = fileURL(for: documentID)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([FreehandHighlight].self, from: data)
    }

    private func save(_ highlights: [FreehandHighlight], documentID: String) throws {
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)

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
