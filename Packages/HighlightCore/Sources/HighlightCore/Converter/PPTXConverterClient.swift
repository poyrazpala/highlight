import CryptoKit
import Foundation

public enum PPTXConverterError: Error, LocalizedError, Sendable {
    case invalidResponse
    case httpStatus(Int)
    case invalidPDF

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: return "The converter returned an invalid response."
        case .httpStatus(let status): return "The converter returned HTTP \(status)."
        case .invalidPDF: return "The converter response was not a PDF."
        }
    }
}

/// Converts PPTX files to PDF through the converter service, caching results by content.
public final class PPTXConverterClient: Sendable {
    public let baseURL: URL
    public let cacheDirectory: URL
    private let session: URLSession

    public init(baseURL: URL, cacheDirectory: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.cacheDirectory = cacheDirectory
        self.session = session
    }

    /// The cache location for a PPTX payload.
    ///
    /// The key is content-addressed, so `originalFilename` does not affect it.
    public func cacheURL(forPPTXData data: Data, originalFilename: String) -> URL {
        let digest = SHA256.hash(data: data)
        let name = digest.map { String(format: "%02x", Int($0)) }.joined()
        return cacheDirectory.appendingPathComponent(name).appendingPathExtension("pdf")
    }

    /// The cached PDF for a PPTX payload, when it has already been converted.
    public func cachedPDFURL(forPPTXData data: Data, originalFilename: String) -> URL? {
        let url = cacheURL(forPPTXData: data, originalFilename: originalFilename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Builds the `multipart/form-data` body sent to the converter.
    public static func buildMultipartBody(fileData: Data, filename: String, boundary: String) -> Data {
        let safeFilename = filename
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")

        var body = Data()
        body.append("--\(boundary)\r\n")
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeFilename)\"\r\n")
        body.append("Content-Type: application/vnd.openxmlformats-officedocument.presentationml.presentation\r\n")
        body.append("\r\n")
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n")
        return body
    }

    /// Converts a PPTX file, returning the cached PDF URL.
    public func convertPPTX(at fileURL: URL) async throws -> URL {
        let pptxData = try Data(contentsOf: fileURL)
        let filename = fileURL.lastPathComponent

        if let cached = cachedPDFURL(forPPTXData: pptxData, originalFilename: filename) {
            return cached
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: baseURL.appendingPathComponent("convert"))
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.buildMultipartBody(
            fileData: pptxData,
            filename: filename,
            boundary: boundary
        )

        let (pdfData, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw PPTXConverterError.invalidResponse
        }
        guard httpResponse.statusCode == 200 else {
            throw PPTXConverterError.httpStatus(httpResponse.statusCode)
        }
        guard pdfData.starts(with: Data("%PDF".utf8)) else {
            throw PPTXConverterError.invalidPDF
        }

        let destination = cacheURL(forPPTXData: pptxData, originalFilename: filename)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try pdfData.write(to: destination, options: .atomic)
        return destination
    }
}

private extension Data {
    mutating func append(_ string: String) {
        append(contentsOf: string.utf8)
    }
}
