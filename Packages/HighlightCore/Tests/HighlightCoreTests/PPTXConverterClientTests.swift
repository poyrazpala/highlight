import Foundation
import Testing
import HighlightCore

@Suite("PPTXConverterClient")
struct PPTXConverterClientTests {
    private func withCacheDirectory<T>(_ body: (URL) throws -> T) throws -> T {
        let cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cacheDirectory) }
        return try body(cacheDirectory)
    }

    private func makeClient(cacheDirectory: URL) -> PPTXConverterClient {
        PPTXConverterClient(
            baseURL: URL(string: "https://converter.example.com")!,
            cacheDirectory: cacheDirectory
        )
    }

    @Test func cacheURLIsDeterministicAndContentAddressed() throws {
        try withCacheDirectory { cacheDirectory in
            let client = makeClient(cacheDirectory: cacheDirectory)
            let data = Data("pptx-bytes".utf8)

            let first = client.cacheURL(forPPTXData: data, originalFilename: "deck.pptx")
            let again = client.cacheURL(forPPTXData: data, originalFilename: "deck.pptx")
            let renamed = client.cacheURL(forPPTXData: data, originalFilename: "renamed.pptx")
            let other = client.cacheURL(forPPTXData: Data("other-bytes".utf8), originalFilename: "deck.pptx")

            #expect(first == again)
            #expect(first == renamed) // The filename must not affect the content-addressed key.
            #expect(first != other)
            #expect(first.pathExtension == "pdf")
            #expect(first.deletingLastPathComponent() == cacheDirectory)
        }
    }

    @Test func cachedPDFURLMissesThenHitsOnceTheFileExists() throws {
        try withCacheDirectory { cacheDirectory in
            let client = makeClient(cacheDirectory: cacheDirectory)
            let data = Data("pptx".utf8)
            let filename = "slides.pptx"

            #expect(client.cachedPDFURL(forPPTXData: data, originalFilename: filename) == nil)

            let url = client.cacheURL(forPPTXData: data, originalFilename: filename)
            try Data("%PDF-1.4".utf8).write(to: url)

            #expect(client.cachedPDFURL(forPPTXData: data, originalFilename: filename) == url)
        }
    }

    @Test func buildMultipartBodyContainsBoundaryFilenameContentTypeAndFileBytes() {
        let fileData = Data("PPTX-CONTENT-123".utf8)
        let boundary = "Boundary-Test-42"

        let body = PPTXConverterClient.buildMultipartBody(
            fileData: fileData,
            filename: "deck.pptx",
            boundary: boundary
        )
        let text = String(decoding: body, as: UTF8.self)

        #expect(text.hasPrefix("--\(boundary)\r\n"))
        #expect(text.contains("Content-Disposition: form-data; name=\"file\"; filename=\"deck.pptx\""))
        #expect(
            text.contains(
                "Content-Type: application/vnd.openxmlformats-officedocument.presentationml.presentation"
            )
        )
        #expect(text.hasSuffix("\r\n--\(boundary)--\r\n"))

        if let headerRange = text.range(of: "\r\n\r\n") {
            #expect(text[headerRange.upperBound...].hasPrefix("PPTX-CONTENT-123"))
        } else {
            Issue.record("Missing multipart header terminator")
        }
    }

    @Test func buildMultipartBodySanitizesFilename() {
        let body = PPTXConverterClient.buildMultipartBody(
            fileData: Data(),
            filename: "bad\"\r\nname.pptx",
            boundary: "B"
        )
        let text = String(decoding: body, as: UTF8.self)

        #expect(text.contains("filename=\"badname.pptx\""))
    }
}
