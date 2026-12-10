#if canImport(UIKit) && canImport(PDFKit)
import HighlightCore
import PDFKit
import UIKit

/// A PDF annotation that renders one persisted freehand highlighter stroke.
///
/// The annotation keeps the owning highlight so the canvas can reconcile
/// annotations with the repository without duplicating them.
final class FreehandInkAnnotation: PDFAnnotation {
    let highlightID: UUID
    let highlight: FreehandHighlight

    init(highlight: FreehandHighlight) {
        self.highlightID = highlight.id
        self.highlight = highlight
        super.init(bounds: highlight.boundingBox.cgRect, forType: .ink, withProperties: nil)

        shouldDisplay = true
        shouldPrint = false
        contents = highlight.extractedText
        let rgb = highlight.color.rgb
        color = UIColor(
            red: CGFloat(rgb.red),
            green: CGFloat(rgb.green),
            blue: CGFloat(rgb.blue),
            alpha: CGFloat(highlight.color.defaultOpacity)
        )
    }

    required init?(coder: NSCoder) {
        fatalError("FreehandInkAnnotation does not support NSCoding.")
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        let stroke = highlight.stroke
        guard !stroke.points.isEmpty else { return }

        context.saveGState()
        defer { context.restoreGState() }

        // PDFKit draws in page space relative to the display box origin.
        if let page = page {
            let origin = page.bounds(for: box).origin
            if origin != .zero {
                context.translateBy(x: -origin.x, y: -origin.y)
            }
        }

        context.clip(to: bounds.insetBy(dx: -1, dy: -1))
        context.setBlendMode(.multiply)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(CGFloat(stroke.lineWidth))

        let rgb = highlight.color.rgb
        let strokeColor = UIColor(
            red: CGFloat(rgb.red),
            green: CGFloat(rgb.green),
            blue: CGFloat(rgb.blue),
            alpha: CGFloat(highlight.color.defaultOpacity)
        )
        context.setStrokeColor(strokeColor.cgColor)
        context.setFillColor(strokeColor.cgColor)

        if stroke.points.count == 1, let point = stroke.points.first {
            let radius = CGFloat(stroke.lineWidth) / 2
            context.fillEllipse(in: CGRect(
                x: CGFloat(point.x) - radius,
                y: CGFloat(point.y) - radius,
                width: radius * 2,
                height: radius * 2
            ))
        } else {
            context.addPath(FreehandStrokePath.path(for: stroke.points))
            context.strokePath()
        }
    }
}

/// Shared smoothing used by both the live overlay and the rendered annotation.
///
/// The polyline is converted to quadratic curves through the midpoints of
/// consecutive sample pairs, which keeps the highlighter soft at any zoom.
enum FreehandStrokePath {
    static func path(for points: [StrokePoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }

        path.move(to: CGPoint(x: CGFloat(first.x), y: CGFloat(first.y)))
        guard points.count > 1 else { return path }

        if points.count == 2, let last = points.last {
            path.addLine(to: CGPoint(x: CGFloat(last.x), y: CGFloat(last.y)))
            return path
        }

        for index in 1..<(points.count - 1) {
            let current = points[index]
            let next = points[index + 1]
            let control = CGPoint(x: CGFloat(current.x), y: CGFloat(current.y))
            let midpoint = CGPoint(
                x: CGFloat((current.x + next.x) / 2),
                y: CGFloat((current.y + next.y) / 2)
            )
            path.addQuadCurve(to: midpoint, control: control)
        }

        if let last = points.last {
            path.addLine(to: CGPoint(x: CGFloat(last.x), y: CGFloat(last.y)))
        }
        return path
    }
}
#endif
