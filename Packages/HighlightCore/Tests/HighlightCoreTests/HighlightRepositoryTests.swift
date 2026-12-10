import Foundation
import Testing
import HighlightCore

@Suite("HighlightRepository")
struct HighlightRepositoryTests {
    private func withRepository<T>(_ body: (HighlightRepository, URL) throws -> T) throws -> T {
        let baseDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: baseDirectory) }
        return try body(HighlightRepository(baseDirectory: baseDirectory), baseDirectory)
    }

    private func makeHighlight(
        id: UUID = UUID(),
        documentID: String = "doc-1",
        pageIndex: Int = 0,
        text: String = "highlighted text",
        color: HighlightColor = .yellow,
        createdAt: Date = Date(timeIntervalSince1970: 1_000)
    ) -> FreehandHighlight {
        FreehandHighlight(
            id: id,
            documentID: documentID,
            pageIndex: pageIndex,
            stroke: HighlightStroke(points: [StrokePoint(x: 10, y: 20), StrokePoint(x: 80, y: 20)]),
            extractedText: text,
            lookupTerm: "lookup",
            turkishSummary: "özet",
            color: color,
            createdAt: createdAt
        )
    }

    @Test func addAndListSortsByCreationDate() throws {
        try withRepository { repository, _ in
            let first = makeHighlight(createdAt: Date(timeIntervalSince1970: 100))
            let second = makeHighlight(createdAt: Date(timeIntervalSince1970: 200))

            repository.add(second)
            repository.add(first)

            #expect(repository.list(forDocument: "doc-1").map(\.id) == [first.id, second.id])
            #expect(repository.list(forDocument: "other-doc").isEmpty)
        }
    }

    @Test func addReplacesExistingHighlightWithSameID() throws {
        try withRepository { repository, _ in
            var highlight = makeHighlight()
            repository.add(highlight)

            highlight.color = .blue
            repository.add(highlight)

            #expect(repository.list(forDocument: "doc-1").count == 1)
            #expect(repository.list(forDocument: "doc-1").first?.color == .blue)
        }
    }

    @Test func listFiltersByPageIndex() throws {
        try withRepository { repository, _ in
            repository.add(makeHighlight(pageIndex: 0))
            repository.add(makeHighlight(pageIndex: 1))
            repository.add(makeHighlight(pageIndex: 1))

            #expect(repository.list(forDocument: "doc-1", pageIndex: 1).count == 2)
            #expect(repository.list(forDocument: "doc-1", pageIndex: 0).count == 1)
            #expect(repository.list(forDocument: "doc-1", pageIndex: 2).isEmpty)
        }
    }

    @Test func updateColorAndDelete() throws {
        try withRepository { repository, _ in
            let highlight = makeHighlight(color: .yellow)
            repository.add(highlight)

            repository.updateColor(id: highlight.id, documentID: highlight.documentID, color: .pink)
            #expect(repository.list(forDocument: "doc-1").first?.color == .pink)

            repository.delete(id: highlight.id, documentID: highlight.documentID)
            #expect(repository.list(forDocument: "doc-1").isEmpty)
        }
    }

    @Test func persistsAcrossRepositoryInstances() throws {
        try withRepository { repository, baseDirectory in
            let highlight = makeHighlight()
            repository.add(highlight)

            let reopened = HighlightRepository(baseDirectory: baseDirectory)
            #expect(reopened.list(forDocument: "doc-1") == [highlight])
        }
    }

    @Test func exportCSVIncludesHeaderAndEscapesFields() throws {
        try withRepository { repository, _ in
            repository.add(
                makeHighlight(
                    text: "He said, \"hi\"\nthere",
                    createdAt: Date(timeIntervalSince1970: 1_000)
                )
            )

            let csv = try repository.exportCSV(forDocument: "doc-1")

            #expect(csv.hasPrefix("page,extracted_text,lookup_term,turkish_summary,color,created_at\n"))
            #expect(csv.contains("\"He said, \"\"hi\"\"\nthere\""))
            #expect(csv.contains(",lookup,özet,yellow,1970-01-01T00:16:40Z"))

            let emptyCSV = try repository.exportCSV(forDocument: "missing")
            #expect(emptyCSV == "page,extracted_text,lookup_term,turkish_summary,color,created_at")
        }
    }

    @Test func listAllMergesAcrossWebAndPDFSourcesNewestFirst() throws {
        try withRepository { repository, _ in
            let webDocID = HighlightRepository.canonicalWebDocumentID(for: "https://example.com/post#section-2")
            #expect(webDocID == "web:https://example.com/post")

            let older = FreehandHighlight.selection(
                documentID: webDocID,
                extractedText: "ubiquitous",
                lookupTerm: "ubiquitous",
                turkishSummary: "her yerde bulunan",
                color: .green,
                createdAt: Date(timeIntervalSince1970: 500),
                sourceTitle: "Example Post",
                sourceURL: "https://example.com/post"
            )
            let newer = makeHighlight(
                documentID: HighlightRepository.pdfFingerprintDocumentID(data: Data("sample-pdf".utf8)),
                text: "resilient",
                color: .pink,
                createdAt: Date(timeIntervalSince1970: 900)
            )

            repository.add(older)
            repository.add(newer)

            let all = repository.listAll()
            #expect(all.map(\.id) == [newer.id, older.id])
            #expect(all.last?.sourceTitle == "Example Post")
            #expect(all.last?.sourceURL == "https://example.com/post")

            let csv = try repository.exportAllCSV()
            #expect(csv.hasPrefix("source_title,source_url,page,extracted_text,lookup_term,turkish_summary,color,created_at\n"))
            #expect(csv.contains("Example Post,https://example.com/post,0,ubiquitous,ubiquitous,her yerde bulunan,green"))
        }
    }
}
