#if canImport(UIKit) && canImport(PDFKit)
import HighlightCore
import PDFKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Hosts a `PDFView` with a transparent, Pencil- and finger-aware freehand painting layer
/// that preserves native two-finger pan and pinch-zoom even while finger painting is active.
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

        container.onCompleteStroke = { [weak coordinator] pageIndex, stroke, phrase, anchor in
            coordinator?.completeStroke(
                pageIndex: pageIndex,
                stroke: stroke,
                phrase: phrase,
                anchor: anchor
            )
        }
        container.onSelectExistingHighlight = { [weak coordinator] highlight, anchor in
            coordinator?.selectHighlight(highlight, anchor: anchor)
        }
        container.onStrokeBegan = { [weak coordinator] in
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
            if let targetPage = document.page(at: clampedIndex), pdfView.currentPage !== targetPage {
                pdfView.go(to: targetPage)
            }
        }

        context.coordinator.syncAnnotations(on: document, highlights: highlights)

        container.highlights = highlights
        container.activeColor = activeColor
        container.allowFingerDrawing = allowFingerDrawing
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
                  let page = pdfView.currentPage,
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

// MARK: - Container & Multi-Touch Painting Coordination

/// Wraps `PDFView` with a passive ink display layer and a single-touch highlighter recognizer
/// so two-finger pan and pinch-zoom always reach `PDFView`'s internal `UIScrollView`.
final class PDFHighlightContainerView: UIView, UIGestureRecognizerDelegate {
    let pdfView = PDFView()
    let inkOverlay = LiveInkRenderView()

    var highlights: [FreehandHighlight] = []
    var activeColor: HighlightColor = .yellow {
        didSet { inkOverlay.activeColor = activeColor }
    }
    var allowFingerDrawing = false {
        didSet {
            if oldValue != allowFingerDrawing {
                updateScrollViewTouchPolicy()
            }
        }
    }

    var onCompleteStroke: ((Int, HighlightStroke, String?, CGRect) -> Void)?
    var onSelectExistingHighlight: ((FreehandHighlight, CGRect) -> Void)?
    var onStrokeBegan: (() -> Void)?

    private let highlighterLineWidth: Double = 16
    private var highlighterRecognizer: HighlighterStrokeGestureRecognizer!

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground

        pdfView.translatesAutoresizingMaskIntoConstraints = false
        inkOverlay.translatesAutoresizingMaskIntoConstraints = false
        inkOverlay.isUserInteractionEnabled = false

        addSubview(pdfView)
        addSubview(inkOverlay)

        NSLayoutConstraint.activate([
            pdfView.leadingAnchor.constraint(equalTo: leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: trailingAnchor),
            pdfView.topAnchor.constraint(equalTo: topAnchor),
            pdfView.bottomAnchor.constraint(equalTo: bottomAnchor),
            inkOverlay.leadingAnchor.constraint(equalTo: pdfView.leadingAnchor),
            inkOverlay.trailingAnchor.constraint(equalTo: pdfView.trailingAnchor),
            inkOverlay.topAnchor.constraint(equalTo: pdfView.topAnchor),
            inkOverlay.bottomAnchor.constraint(equalTo: pdfView.bottomAnchor)
        ])

        let recognizer = HighlighterStrokeGestureRecognizer()
        recognizer.delegate = self
        recognizer.container = self
        addGestureRecognizer(recognizer)
        self.highlighterRecognizer = recognizer
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateScrollViewTouchPolicy()
    }

    private func findPDFScrollView(in root: UIView) -> UIScrollView? {
        if let scrollView = root as? UIScrollView {
            return scrollView
        }
        for subview in root.subviews {
            if let found = findPDFScrollView(in: subview) {
                return found
            }
        }
        return nil
    }

    private func updateScrollViewTouchPolicy() {
        guard let scrollView = findPDFScrollView(in: pdfView) else { return }
        // In finger-painting mode, 1 finger paints/taps words while 2 fingers pan & zoom smoothly.
        let desiredMinTouches = allowFingerDrawing ? 2 : 1
        if scrollView.panGestureRecognizer.minimumNumberOfTouches != desiredMinTouches {
            scrollView.panGestureRecognizer.minimumNumberOfTouches = desiredMinTouches
        }
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        // Allow simultaneous evaluation while waiting to disambiguate 1-finger paint vs 2-finger pinch/pan.
        if otherGestureRecognizer is UIPinchGestureRecognizer {
            return true
        }
        if let pan = otherGestureRecognizer as? UIPanGestureRecognizer,
           pan.minimumNumberOfTouches >= 2 {
            return true
        }
        return false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        // Prevent PDFView's internal 1-finger text-selection drag/long-press from stealing active highlighter strokes.
        guard gestureRecognizer === highlighterRecognizer, allowFingerDrawing else {
            return false
        }
        if otherGestureRecognizer is UIPinchGestureRecognizer {
            return false
        }
        if let pan = otherGestureRecognizer as? UIPanGestureRecognizer, pan.minimumNumberOfTouches >= 2 {
            return false
        }
        return true
    }

    // MARK: Hit testing & Word Extraction Helpers

    fileprivate func highlight(at point: CGPoint) -> FreehandHighlight? {
        guard let page = pdfView.page(for: point, nearest: true),
              let document = pdfView.document else { return nil }

        let pagePoint = pdfView.convert(point, to: page)
        let pageIndex = document.index(for: page)
        let candidates = highlights.filter { $0.pageIndex == pageIndex }

        return StrokeWordExtractor.hitTest(
            point: StrokePoint(x: Double(pagePoint.x), y: Double(pagePoint.y)),
            in: candidates,
            padding: 10.0
        )
    }

    fileprivate func notifySelection(_ highlight: FreehandHighlight) {
        guard let page = pdfView.document?.page(at: highlight.pageIndex) else { return }
        let anchor = pdfView.convert(highlight.boundingBox.cgRect, from: page)
        onSelectExistingHighlight?(highlight, anchor)
    }

    /// Highlights a single tapped word when the user taps directly on text in painting mode.
    fileprivate func highlightWordAtTap(_ location: CGPoint) -> Bool {
        guard let page = pdfView.page(for: location, nearest: true),
              let document = pdfView.document else { return false }

        let pagePoint = pdfView.convert(location, to: page)
        guard let selection = page.selectionForWord(at: pagePoint),
              let rawWord = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawWord.isEmpty else {
            return false
        }

        let wordBounds = selection.bounds(for: page)
        guard !wordBounds.isEmpty else { return false }

        let midY = Double(wordBounds.midY)
        let lineWidth = max(min(Double(wordBounds.height) * 0.95, 20.0), 12.0)
        let pagePoints = [
            StrokePoint(x: Double(wordBounds.minX) + 1.0, y: midY),
            StrokePoint(x: Double(wordBounds.maxX) - 1.0, y: midY)
        ]
        let stroke = HighlightStroke(points: pagePoints, lineWidth: lineWidth)
        let cleaned = StrokeWordExtractor.extractPhrase(
            from: [WordHit(word: rawWord, rect: HighlightRect(cgRect: wordBounds))]
        ) ?? rawWord
        let pageIndex = document.index(for: page)
        let viewAnchor = pdfView.convert(wordBounds, from: page)
        onCompleteStroke?(pageIndex, stroke, cleaned, viewAnchor)
        return true
    }

    fileprivate func commitFreehandStroke(points: [StrokePoint], page: PDFPage) {
        guard let document = pdfView.document, !points.isEmpty else { return }

        let pagePoints = points.map { point -> StrokePoint in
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
        let samples = StrokeWordExtractor.sampleCenterline(points: pagePoints, step: 4.5)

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

        let phrase = StrokeWordExtractor.extractPhrase(
            from: StrokeWordExtractor.coveredHits(hits, samples: samples, step: 4.5)
        )
        let pageIndex = document.index(for: page)
        let anchor = anchorRect(for: points)
        onCompleteStroke?(pageIndex, stroke, phrase, anchor)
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
}

// MARK: - Passive Live Ink View

final class LiveInkRenderView: UIView {
    var activeColor: HighlightColor = .yellow
    var livePoints: [StrokePoint] = [] {
        didSet { setNeedsDisplay() }
    }
    private let highlighterLineWidth: CGFloat = 16

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), !livePoints.isEmpty else { return }

        context.saveGState()
        defer { context.restoreGState() }

        context.setBlendMode(.multiply)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(highlighterLineWidth)

        let rgb = activeColor.rgb
        let color = UIColor(
            red: CGFloat(rgb.red),
            green: CGFloat(rgb.green),
            blue: CGFloat(rgb.blue),
            alpha: 0.34
        )
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)

        if livePoints.count == 1, let point = livePoints.first {
            let radius = highlighterLineWidth / 2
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
}

// MARK: - Single-Touch / Pencil Highlighter Gesture Recognizer

private final class HighlighterStrokeGestureRecognizer: UIGestureRecognizer {
    weak var container: PDFHighlightContainerView?

    private var trackedTouch: UITouch?
    private var activeTouchCount = 0
    private var startLocation: CGPoint = .zero
    private var activePage: PDFPage?
    private var points: [StrokePoint] = []
    private var didBeginDrawing = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func reset() {
        super.reset()
        trackedTouch = nil
        activeTouchCount = 0
        startLocation = .zero
        activePage = nil
        points.removeAll()
        didBeginDrawing = false
        container?.inkOverlay.livePoints = []
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard let container else {
            state = .failed
            return
        }

        activeTouchCount += touches.count

        // If a second finger touches down (pinch-zoom or two-finger pan), immediately yield to PDFView.
        let totalEventTouches = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? activeTouchCount
        if totalEventTouches > 1 {
            if points.count < 12 {
                container.inkOverlay.livePoints = []
                state = didBeginDrawing ? .cancelled : .failed
                return
            }
        }

        guard trackedTouch == nil else { return }

        if let pencilTouch = touches.first(where: { $0.type == .pencil }) {
            let loc = pencilTouch.location(in: container)
            guard let page = container.pdfView.page(for: loc, nearest: true) ?? container.pdfView.currentPage else {
                state = .failed
                return
            }
            trackedTouch = pencilTouch
            startLocation = loc
            activePage = page
            didBeginDrawing = true
            points = [StrokePoint(x: Double(loc.x), y: Double(loc.y), force: normalizedForce(for: pencilTouch))]
            container.inkOverlay.livePoints = points
            container.onStrokeBegan?()
            state = .began
            return
        }

        guard let directTouch = touches.first(where: { $0.type == .direct }) else {
            state = .failed
            return
        }

        let loc = directTouch.location(in: container)
        if container.allowFingerDrawing {
            guard let page = container.pdfView.page(for: loc, nearest: true) ?? container.pdfView.currentPage else {
                state = .failed
                return
            }
            trackedTouch = directTouch
            startLocation = loc
            activePage = page
            points = [StrokePoint(x: Double(loc.x), y: Double(loc.y), force: 1.0)]
            // Stay in .possible until finger moves >= 6pt so 2-finger pinch/scroll can start cleanly.
        } else if container.highlight(at: loc) != nil {
            trackedTouch = directTouch
            startLocation = loc
        } else {
            state = .failed
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let container, let touch = trackedTouch, touches.contains(touch) else { return }

        let totalEventTouches = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? activeTouchCount
        if touch.type == .direct && totalEventTouches > 1 && points.count < 12 {
            container.inkOverlay.livePoints = []
            state = didBeginDrawing ? .cancelled : .failed
            return
        }

        let loc = touch.location(in: container)
        let moved = hypot(loc.x - startLocation.x, loc.y - startLocation.y)

        if touch.type == .direct && !container.allowFingerDrawing {
            if moved > 8 {
                state = .failed
            }
            return
        }

        if !didBeginDrawing {
            guard moved >= 5 else { return }
            didBeginDrawing = true
            container.onStrokeBegan?()
            state = .began
        } else {
            state = .changed
        }

        let samples = event.coalescedTouches(for: touch) ?? [touch]
        for sample in samples {
            let p = sample.location(in: container)
            appendPoint(p, force: normalizedForce(for: sample))
        }
        container.inkOverlay.livePoints = points
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        activeTouchCount = max(0, activeTouchCount - touches.count)
        guard let container, let touch = trackedTouch, touches.contains(touch) else { return }

        let end = touch.location(in: container)
        let moved = hypot(end.x - startLocation.x, end.y - startLocation.y)

        if didBeginDrawing {
            appendPoint(end, force: normalizedForce(for: touch))
            if let page = activePage {
                container.commitFreehandStroke(points: points, page: page)
            }
            container.inkOverlay.livePoints = []
            state = .ended
            return
        }

        // Clean single tap (< 8pt movement)
        if moved < 8 {
            if let existing = container.highlight(at: startLocation) {
                container.notifySelection(existing)
                state = .ended
                return
            }
            if container.allowFingerDrawing, container.highlightWordAtTap(startLocation) {
                state = .ended
                return
            }
        }

        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        container?.inkOverlay.livePoints = []
        state = didBeginDrawing ? .cancelled : .failed
    }

    private func appendPoint(_ location: CGPoint, force: Double) {
        guard let last = points.last else {
            points = [StrokePoint(x: Double(location.x), y: Double(location.y), force: force)]
            return
        }
        let dx = Double(location.x) - last.x
        let dy = Double(location.y) - last.y
        guard dx * dx + dy * dy >= 1 else { return }
        points.append(StrokePoint(x: Double(location.x), y: Double(location.y), force: force))
    }

    private func normalizedForce(for touch: UITouch) -> Double {
        guard touch.type == .pencil, touch.maximumPossibleForce > 0 else { return 1.0 }
        let normalized = touch.force / touch.maximumPossibleForce
        return Double(min(max(normalized, 0.05), 1.0))
    }
}
#endif
