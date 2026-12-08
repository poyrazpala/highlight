#if canImport(UIKit) && canImport(PDFKit)
import HighlightCore
import PDFKit
import SwiftUI
import UIKit

/// Hosts a `PDFView` with a transparent, Pencil-aware freehand drawing overlay.
struct PDFHighlightCanvasView: UIViewRepresentable {
    let document: PDFDocument
    let highlights: [FreehandHighlight]
    let activeColor: HighlightColor
    let allowFingerDrawing: Bool
    @Binding var currentPageIndex: Int

    var onCompleteStroke: (Int, HighlightStroke, String?, CGRect) -> Void
    var onSelectExistingHighlight: (FreehandHighlight, CGRect) -> Void
    var onStrokeBegan: () -> Void = {}
    var onScrollOrZoom: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> PDFHighlightContainerView {
        let container = PDFHighlightContainerView()
        let pdfView = container.pdfView
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.backgroundColor = .systemGroupedBackground

        let coordinator = context.coordinator
        coordinator.pdfView = pdfView
        coordinator.startObserving(pdfView)

        let overlay = container.overlay
        overlay.onCompleteStroke = { [weak coordinator] pageIndex, stroke, phrase, anchor in
            coordinator?.completeStroke(
                pageIndex: pageIndex,
                stroke: stroke,
                phrase: phrase,
                anchor: anchor
            )
        }
        overlay.onSelectExistingHighlight = { [weak coordinator] highlight, anchor in
            coordinator?.selectHighlight(highlight, anchor: anchor)
        }
        overlay.onStrokeBegan = { [weak coordinator] in
            coordinator?.strokeBegan()
        }

        return container
    }

    func updateUIView(_ container: PDFHighlightContainerView, context: Context) {
        context.coordinator.parent = self
        let pdfView = container.pdfView

        if pdfView.document !== document {
            pdfView.document = document
            context.coordinator.resetAnnotationCache()
        }

        let pageCount = document.pageCount
        if pageCount > 0 {
            let clampedIndex = min(max(currentPageIndex, 0), pageCount - 1)
            if let targetPage = document.page(at: clampedIndex), pdfView.page !== targetPage {
                pdfView.go(to: targetPage)
            }
        }

        context.coordinator.syncAnnotations(on: document, highlights: highlights)

        let overlay = container.overlay
        overlay.pdfView = pdfView
        overlay.highlights = highlights
        overlay.activeColor = activeColor
        overlay.allowFingerDrawing = allowFingerDrawing
        pdfView.setNeedsDisplay()
    }

    static func dismantleUIView(_ uiView: PDFHighlightContainerView, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    // MARK: - Coordinator

    final class Coordinator {
        var parent: PDFHighlightCanvasView
        weak var pdfView: PDFView?

        private var observers: [NSObjectProtocol] = []
        private var annotatedPageIndices: Set<Int> = []
        private var hasSyncedOnce = false

        init(_ parent: PDFHighlightCanvasView) {
            self.parent = parent
        }

        deinit {
            stopObserving()
        }

        func startObserving(_ pdfView: PDFView) {
            stopObserving()
            let center = NotificationCenter.default

            observers.append(center.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self] _ in
                self?.pageChanged()
            })

            observers.append(center.addObserver(
                forName: .PDFViewVisiblePagesChanged,
                object: pdfView,
                queue: .main
            ) { [weak self] _ in
                self?.scrolledOrZoomed()
            })

            observers.append(center.addObserver(
                forName: .PDFViewScaleChanged,
                object: pdfView,
                queue: .main
            ) { [weak self] _ in
                self?.scrolledOrZoomed()
            })
        }

        func stopObserving() {
            let center = NotificationCenter.default
            observers.forEach { center.removeObserver($0) }
            observers.removeAll()
        }

        func resetAnnotationCache() {
            annotatedPageIndices.removeAll()
            hasSyncedOnce = false
        }

        func completeStroke(pageIndex: Int, stroke: HighlightStroke, phrase: String?, anchor: CGRect) {
            parent.onCompleteStroke(pageIndex, stroke, phrase, anchor)
        }

        func selectHighlight(_ highlight: FreehandHighlight, anchor: CGRect) {
            parent.onSelectExistingHighlight(highlight, anchor)
        }

        func strokeBegan() {
            parent.onStrokeBegan()
        }

        // MARK: Annotation reconciliation

        func syncAnnotations(on document: PDFDocument, highlights: [FreehandHighlight]) {
            if !hasSyncedOnce {
                annotatedPageIndices.formUnion(0..<document.pageCount)
                hasSyncedOnce = true
            }

            let desiredPages = Set(highlights.map(\.pageIndex))
            let pagesToSync = annotatedPageIndices.union(desiredPages)

            for pageIndex in pagesToSync {
                guard let page = document.page(at: pageIndex) else {
                    annotatedPageIndices.remove(pageIndex)
                    continue
                }
                page.displaysAnnotations = true

                let desired = highlights.filter { $0.pageIndex == pageIndex }
                let existing = page.annotations.compactMap { $0 as? FreehandInkAnnotation }

                var seenIDs = Set<UUID>()
                for annotation in existing {
                    let isFirst = seenIDs.insert(annotation.highlightID).inserted
                    let isWanted = desired.contains { $0.id == annotation.highlightID }
                    if !isFirst || !isWanted {
                        page.removeAnnotation(annotation)
                    }
                }

                let remaining = page.annotations.compactMap { $0 as? FreehandInkAnnotation }
                for highlight in desired {
                    if let annotation = remaining.first(where: { $0.highlightID == highlight.id }) {
                        guard annotation.highlight != highlight else { continue }
                        page.removeAnnotation(annotation)
                        page.addAnnotation(FreehandInkAnnotation(highlight: highlight))
                    } else {
                        page.addAnnotation(FreehandInkAnnotation(highlight: highlight))
                    }
                }

                if desired.isEmpty {
                    annotatedPageIndices.remove(pageIndex)
                } else {
                    annotatedPageIndices.insert(pageIndex)
                }
            }
        }

        // MARK: Notifications

        private func pageChanged() {
            guard let pdfView = pdfView,
                  let page = pdfView.page,
                  let document = pdfView.document else { return }

            let index = document.index(for: page)
            guard parent.currentPageIndex != index else { return }

            DispatchQueue.main.async { [weak self] in
                guard let self, self.parent.currentPageIndex != index else { return }
                self.parent.currentPageIndex = index
            }
        }

        private func scrolledOrZoomed() {
            parent.onScrollOrZoom()
        }
    }
}

// MARK: - Container

/// Keeps the PDF view and the drawing overlay in the same coordinate space.
final class PDFHighlightContainerView: UIView {
    let pdfView = PDFView()
    let overlay = FreehandPencilOverlayView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground

        pdfView.translatesAutoresizingMaskIntoConstraints = false
        overlay.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pdfView)
        addSubview(overlay)

        NSLayoutConstraint.activate([
            pdfView.leadingAnchor.constraint(equalTo: leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: trailingAnchor),
            pdfView.topAnchor.constraint(equalTo: topAnchor),
            pdfView.bottomAnchor.constraint(equalTo: bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: pdfView.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: pdfView.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: pdfView.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: pdfView.bottomAnchor)
        ])

        overlay.pdfView = pdfView
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - Pencil overlay

/// A transparent overlay that captures Apple Pencil (and optionally finger)
/// strokes while letting ordinary finger gestures reach the PDF view.
final class FreehandPencilOverlayView: UIView {
    weak var pdfView: PDFView?

    var highlights: [FreehandHighlight] = []
    var activeColor: HighlightColor = .yellow
    var allowFingerDrawing = false

    var onCompleteStroke: ((Int, HighlightStroke, String?, CGRect) -> Void)?
    var onSelectExistingHighlight: ((FreehandHighlight, CGRect) -> Void)?
    var onStrokeBegan: (() -> Void)?

    private let highlighterLineWidth: Double = 16

    private var livePoints: [StrokePoint] = []
    private var activeTouch: UITouch?
    private var activePage: PDFPage?
    private var strokeStartLocation: CGPoint?
    private var pendingTapLocation: CGPoint?
    private var isDrawingStroke = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = true
        isUserInteractionEnabled = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Hit testing

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01, bounds.contains(point) else {
            return nil
        }

        let touch = event?.allTouches?.first
        if touch?.type == .pencil {
            return self
        }
        if allowFingerDrawing {
            return self
        }
        if touch?.type == .direct, highlight(at: point) != nil {
            return self
        }
        return nil
    }

    // MARK: Touch handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouch == nil else { return }
        guard let touch = touches.first(where: { $0.type == .pencil }) ?? touches.first else { return }

        let location = touch.location(in: self)
        activeTouch = touch
        strokeStartLocation = location
        pendingTapLocation = nil

        if touch.type == .pencil || allowFingerDrawing {
            beginStroke(at: location, force: normalizedForce(for: touch))
        } else if touch.type == .direct {
            pendingTapLocation = location
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch), isDrawingStroke else { return }

        let samples = event?.coalescedTouches(for: touch) ?? [touch]
        for sample in samples {
            appendPoint(sample.location(in: self), force: normalizedForce(for: sample))
        }
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        let end = touch.location(in: self)

        if isDrawingStroke {
            appendPoint(end, force: normalizedForce(for: touch))
            let start = strokeStartLocation ?? end
            let moved = hypot(Double(end.x - start.x), Double(end.y - start.y))

            if touch.type == .direct, moved < 8, let existing = highlight(at: start) {
                notifySelection(existing)
            } else {
                finishStroke()
            }
        } else if let pendingTapLocation,
                  let start = strokeStartLocation,
                  hypot(Double(end.x - start.x), Double(end.y - start.y)) < 8,
                  let existing = highlight(at: pendingTapLocation) {
            notifySelection(existing)
        }

        resetStrokeState()
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        resetStrokeState()
        setNeedsDisplay()
    }

    // MARK: Live rendering

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), !livePoints.isEmpty else { return }

        context.saveGState()
        defer { context.restoreGState() }

        context.setBlendMode(.multiply)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(CGFloat(highlighterLineWidth))

        let rgb = activeColor.rgb
        let color = UIColor(
            red: CGFloat(rgb.red),
            green: CGFloat(rgb.green),
            blue: CGFloat(rgb.blue),
            alpha: 0.3
        )
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)

        if livePoints.count == 1, let point = livePoints.first {
            let radius = CGFloat(highlighterLineWidth) / 2
            context.fillEllipse(in: CGRect(
                x: CGFloat(point.x) - radius,
                y: CGFloat(point.y) - radius,
                width: radius * 2,
                height: radius * 2
            ))
        } else {
            context.addPath(FreehandStrokePath.path(for: livePoints))
            context.strokePath()
        }
    }

    // MARK: Stroke lifecycle

    private func beginStroke(at location: CGPoint, force: Double) {
        guard let pdfView = pdfView,
              let page = pdfView.page(for: location, nearest: true) ?? pdfView.page else { return }

        activePage = page
        livePoints = [StrokePoint(x: Double(location.x), y: Double(location.y), force: force)]
        isDrawingStroke = true
        onStrokeBegan?()
        setNeedsDisplay()
    }

    private func appendPoint(_ location: CGPoint, force: Double) {
        guard let last = livePoints.last else {
            livePoints = [StrokePoint(x: Double(location.x), y: Double(location.y), force: force)]
            return
        }

        let dx = Double(location.x) - last.x
        let dy = Double(location.y) - last.y
        guard dx * dx + dy * dy >= 1 else { return }
        livePoints.append(StrokePoint(x: Double(location.x), y: Double(location.y), force: force))
    }

    private func finishStroke() {
        guard let pdfView = pdfView,
              let page = activePage,
              let document = pdfView.document,
              !livePoints.isEmpty else { return }

        let pagePoints = livePoints.map { point -> StrokePoint in
            let converted = pdfView.convert(
                CGPoint(x: CGFloat(point.x), y: CGFloat(point.y)),
                to: page
            )
            return StrokePoint(
                x: Double(converted.x),
                y: Double(converted.y),
                force: point.force
            )
        }

        let stroke = HighlightStroke(points: pagePoints, lineWidth: highlighterLineWidth)
        let samples = StrokeWordExtractor.sampleCenterline(points: pagePoints, step: 5.0)

        var hits: [WordHit] = []
        for offset in StrokeWordExtractor.verticalFallbackOffsets() {
            var offsetHits: [WordHit] = []
            for sample in samples {
                let query = CGPoint(
                    x: CGFloat(sample.x),
                    y: CGFloat(sample.y + offset)
                )
                guard let selection = page.selectionForWord(at: query),
                      let word = selection.string,
                      !word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }

                let selectionBounds = selection.bounds(for: page)
                guard !selectionBounds.isEmpty else { continue }
                offsetHits.append(WordHit(
                    word: word,
                    rect: HighlightRect(cgRect: selectionBounds)
                ))
            }

            if !offsetHits.isEmpty {
                hits = offsetHits
                break
            }
        }

        let phrase = StrokeWordExtractor.extractPhrase(from: hits)
        let pageIndex = document.index(for: page)
        let anchor = anchorRect(for: livePoints)
        onCompleteStroke?(pageIndex, stroke, phrase, anchor)
    }

    private func resetStrokeState() {
        livePoints.removeAll()
        activeTouch = nil
        activePage = nil
        strokeStartLocation = nil
        pendingTapLocation = nil
        isDrawingStroke = false
    }

    // MARK: Geometry

    private func highlight(at point: CGPoint) -> FreehandHighlight? {
        guard let pdfView = pdfView,
              let page = pdfView.page(for: point, nearest: true),
              let document = pdfView.document else { return nil }

        let pagePoint = pdfView.convert(point, to: page)
        let pageIndex = document.index(for: page)
        let candidates = highlights.filter { $0.pageIndex == pageIndex }

        return StrokeWordExtractor.hitTest(
            point: StrokePoint(x: Double(pagePoint.x), y: Double(pagePoint.y)),
            in: candidates
        )
    }

    private func notifySelection(_ highlight: FreehandHighlight) {
        guard let pdfView = pdfView,
              let page = pdfView.document?.page(at: highlight.pageIndex) else { return }

        let anchor = pdfView.convert(highlight.boundingBox.cgRect, from: page)
        onSelectExistingHighlight?(highlight, anchor)
    }

    private func anchorRect(for points: [StrokePoint]) -> CGRect {
        guard let first = points.first else { return .zero }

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

        let inset = highlighterLineWidth / 2
        return CGRect(
            x: CGFloat(minX - inset),
            y: CGFloat(minY - inset),
            width: CGFloat(maxX - minX + highlighterLineWidth),
            height: CGFloat(maxY - minY + highlighterLineWidth)
        )
    }

    private func normalizedForce(for touch: UITouch) -> Double {
        guard touch.type == .pencil, touch.maximumPossibleForce > 0 else { return 1.0 }
        let normalized = touch.force / touch.maximumPossibleForce
        return Double(min(max(normalized, 0.05), 1.0))
    }
}
#endif
