import Foundation
import Testing
import HighlightCore

/// What must not happen to a reader's vocabulary, whatever state the files are in.
@Suite("HighlightRepository safety")
struct HighlightRepositorySafetyTests {
    private func withDirectory<T>(_ body: (URL) throws -> T) throws -> T {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        return try body(directory)
    }

    private func highlight(_ text: String) -> FreehandHighlight {
        FreehandHighlight(
            id: UUID(), documentID: "doc", pageIndex: 0,
            stroke: HighlightStroke(points: [StrokePoint(x: 1, y: 2)]),
            extractedText: text, lookupTerm: nil, turkishSummary: nil,
            color: .yellow, createdAt: Date(timeIntervalSince1970: 1_000)
        )
    }

    private func files(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    }

    private func documentFile(in directory: URL) throws -> URL {
        try #require(try files(in: directory).first { $0.pathExtension == "json" })
    }

    @Test func damagedFileIsSetAsideRatherThanOverwritten() throws {
        try withDirectory { directory in
            HighlightRepository(baseDirectory: directory).add(highlight("old"))
            let file = try documentFile(in: directory)
            let damaged = try Data(contentsOf: file).dropLast(5)
            try damaged.write(to: file)

            let repository = HighlightRepository(baseDirectory: directory)
            repository.add(highlight("new"))

            #expect(repository.list(forDocument: "doc").map(\.extractedText) == ["new"])
            let kept = try files(in: directory).contains { try Data(contentsOf: $0) == damaged }
            #expect(kept, "the damaged file is gone")
        }
    }

    @Test func oneUnreadableEntryDoesNotHideTheOthers() throws {
        try withDirectory { directory in
            let repository = HighlightRepository(baseDirectory: directory)
            repository.add(highlight("first"))
            repository.add(highlight("second"))
            let file = try documentFile(in: directory)
            var items = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
            // As a later version of the app might write it.
            items[0]["color"] = "ultraviolet"
            let original = try JSONSerialization.data(withJSONObject: items)
            try original.write(to: file)

            #expect(repository.list(forDocument: "doc").count == 1)
            #expect(repository.listAll().count == 1)
            repository.add(highlight("third"))
            #expect(repository.list(forDocument: "doc").count == 2)
            #expect(try files(in: directory).contains { try Data(contentsOf: $0) == original })
        }
    }

    @Test func fileThatCannotBeReadIsLeftAlone() throws {
        try withDirectory { directory in
            let repository = HighlightRepository(baseDirectory: directory)
            repository.add(highlight("old"))
            let file = try documentFile(in: directory)
            // As when the iPad is locked and its files are encrypted.
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
            repository.add(highlight("new"))
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)

            #expect(repository.list(forDocument: "doc").map(\.extractedText) == ["old"])
        }
    }

    @Test func appAndExtensionCanWriteAtTheSameTime() throws {
        try withDirectory { directory in
            // Separate instances share no memory lock, like separate processes.
            let repositories = (0..<4).map { _ in HighlightRepository(baseDirectory: directory) }
            DispatchQueue.concurrentPerform(iterations: 200) { index in
                repositories[index % 4].add(highlight("word \(index)"))
            }
            #expect(repositories[0].list(forDocument: "doc").count == 200)
        }
    }
}
