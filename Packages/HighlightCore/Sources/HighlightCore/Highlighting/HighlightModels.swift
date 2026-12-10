import CoreGraphics
import Foundation

/// The highlighter colors available to the reader.
public enum HighlightColor: String, Codable, CaseIterable, Sendable {
    case yellow
    case green
    case blue
    case pink

    /// The color's RGB components in the 0...1 range.
    public var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .yellow: return (red: 1.00, green: 0.84, blue: 0.25)
        case .green: return (red: 0.42, green: 0.82, blue: 0.45)
        case .blue: return (red: 0.36, green: 0.64, blue: 1.00)
        case .pink: return (red: 1.00, green: 0.45, blue: 0.68)
        }
    }

    /// The opacity used when rendering the highlight.
    public var defaultOpacity: Double { 0.38 }

    /// The Turkish display name.
    public var localizedLabel: String {
        switch self {
        case .yellow: return "Sarı"
        case .green: return "Yeşil"
        case .blue: return "Mavi"
        case .pink: return "Pembe"
        }
    }
}

/// A single sampled point of a freehand stroke.
public struct StrokePoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var force: Double

    public init(x: Double, y: Double, force: Double = 1.0) {
        self.x = x
        self.y = y
        self.force = force
    }
}

/// An axis-aligned rectangle in PDF page coordinates.
public struct HighlightRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(cgRect: CGRect) {
        self.init(
            x: cgRect.origin.x,
            y: cgRect.origin.y,
            width: cgRect.size.width,
            height: cgRect.size.height
        )
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    /// The rectangle grown by `amount` on every side.
    func expanded(by amount: Double) -> HighlightRect {
        HighlightRect(
            x: x - amount,
            y: y - amount,
            width: width + 2 * amount,
            height: height + 2 * amount
        )
    }

    func contains(_ point: StrokePoint) -> Bool {
        point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height
    }

    var area: Double {
        max(0, width) * max(0, height)
    }

    func intersectionArea(with other: HighlightRect) -> Double {
        let overlapWidth = min(x + width, other.x + other.width) - max(x, other.x)
        let overlapHeight = min(y + height, other.y + other.height) - max(y, other.y)
        return max(0, overlapWidth) * max(0, overlapHeight)
    }
}

/// A freehand highlighter stroke.
public struct HighlightStroke: Codable, Equatable, Sendable {
    public var points: [StrokePoint]
    public var lineWidth: Double

    public init(points: [StrokePoint], lineWidth: Double = 16.0) {
        self.points = points
        self.lineWidth = lineWidth
    }

    /// Bounding box of the rendered stroke, including half the line width.
    public func boundingBox() -> HighlightRect {
        guard let first = points.first else {
            return HighlightRect(x: 0, y: 0, width: 0, height: 0)
        }

        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y

        for point in points.dropFirst() {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }

        let inset = lineWidth / 2
        return HighlightRect(
            x: minX - inset,
            y: minY - inset,
            width: maxX - minX + lineWidth,
            height: maxY - minY + lineWidth
        )
    }
}

/// A persisted highlight together with the text it covers.
public struct FreehandHighlight: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var documentID: String
    public var pageIndex: Int
    public var stroke: HighlightStroke
    public var boundingBox: HighlightRect
    public var extractedText: String
    public var lookupTerm: String?
    public var turkishSummary: String?
    public var color: HighlightColor
    public var createdAt: Date
    public var sourceTitle: String?
    public var sourceURL: String?

    public init(
        id: UUID = UUID(),
        documentID: String,
        pageIndex: Int,
        stroke: HighlightStroke,
        extractedText: String,
        lookupTerm: String? = nil,
        turkishSummary: String? = nil,
        color: HighlightColor,
        createdAt: Date = Date(),
        boundingBox: HighlightRect? = nil,
        sourceTitle: String? = nil,
        sourceURL: String? = nil
    ) {
        self.id = id
        self.documentID = documentID
        self.pageIndex = pageIndex
        self.stroke = stroke
        self.boundingBox = boundingBox ?? stroke.boundingBox()
        self.extractedText = extractedText
        self.lookupTerm = lookupTerm
        self.turkishSummary = turkishSummary
        self.color = color
        self.createdAt = createdAt
        self.sourceTitle = sourceTitle
        self.sourceURL = sourceURL
    }

    /// Creates a stroke-free highlight captured from web text selection or Share/Action Extension.
    public static func selection(
        id: UUID = UUID(),
        documentID: String,
        pageIndex: Int = 0,
        extractedText: String,
        lookupTerm: String? = nil,
        turkishSummary: String? = nil,
        color: HighlightColor = .yellow,
        createdAt: Date = Date(),
        sourceTitle: String? = nil,
        sourceURL: String? = nil
    ) -> FreehandHighlight {
        FreehandHighlight(
            id: id,
            documentID: documentID,
            pageIndex: pageIndex,
            stroke: HighlightStroke(points: [], lineWidth: 0),
            extractedText: extractedText,
            lookupTerm: lookupTerm,
            turkishSummary: turkishSummary,
            color: color,
            createdAt: createdAt,
            boundingBox: HighlightRect(x: 0, y: 0, width: 0, height: 0),
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        )
    }
}
