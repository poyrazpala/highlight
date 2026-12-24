import Foundation

/// A word recognized under a highlight stroke, with its page rectangle.
public struct WordHit: Equatable, Sendable {
    public let word: String
    public let rect: HighlightRect

    public init(word: String, rect: HighlightRect) {
        self.word = word
        self.rect = rect
    }
}

/// Turns freehand strokes into the words they cover.
public struct StrokeWordExtractor: Sendable {
    public init() {}

    /// Resamples a polyline at roughly `step` spacing, keeping both endpoints.
    public static func sampleCenterline(points: [StrokePoint], step: Double = 5.0) -> [StrokePoint] {
        guard points.count > 1, step > 0 else { return points }

        var cumulative: [Double] = [0]
        cumulative.reserveCapacity(points.count)
        for (start, end) in zip(points, points.dropFirst()) {
            let length = hypot(end.x - start.x, end.y - start.y)
            cumulative.append(cumulative[cumulative.count - 1] + length)
        }

        let total = cumulative[cumulative.count - 1]
        guard total > 0 else { return [points[0]] }

        var samples: [StrokePoint] = []
        var segment = 0
        var distance = 0.0

        while distance < total {
            while segment < points.count - 2, cumulative[segment + 1] < distance {
                segment += 1
            }

            let start = points[segment]
            let end = points[segment + 1]
            let segmentLength = cumulative[segment + 1] - cumulative[segment]
            let t = segmentLength > 0 ? (distance - cumulative[segment]) / segmentLength : 0

            samples.append(
                StrokePoint(
                    x: start.x + (end.x - start.x) * t,
                    y: start.y + (end.y - start.y) * t,
                    force: start.force + (end.force - start.force) * t
                )
            )
            distance += step
        }

        if let last = points.last, samples.last != last {
            samples.append(last)
        }
        return samples
    }

    /// Offsets tried when no word intersects the stroke horizontally.
    public static func verticalFallbackOffsets(tolerance: Double = 6.0) -> [Double] {
        [0, tolerance, -tolerance]
    }

    /// Drops words the stroke only brushed past, e.g. a neighbour touched by overshooting.
    ///
    /// Keeps every hit covered for at least `minimumCoverage` of its length, or the best
    /// covered one when none reaches it. `step` is the spacing the samples were taken at.
    public static func coveredHits(
        _ hits: [WordHit],
        samples: [StrokePoint],
        step: Double = 5.0,
        minimumCoverage: Double = 0.4
    ) -> [WordHit] {
        let slack = 10.0
        let scored = deduplicated(hits).map { hit -> (hit: WordHit, coverage: Double) in
            let rect = hit.rect
            let inside = samples.filter {
                $0.x >= rect.x && $0.x <= rect.x + rect.width
                    && $0.y >= rect.y - slack && $0.y <= rect.y + rect.height + slack
            }
            guard let minX = inside.map(\.x).min(), let maxX = inside.map(\.x).max(),
                  let minY = inside.map(\.y).min(), let maxY = inside.map(\.y).max() else {
                return (hit, 0)
            }
            let isVertical = rect.height > rect.width * 2
            let extent = isVertical ? maxY - minY : maxX - minX
            let length = isVertical ? rect.height : rect.width
            return (hit, length > 0 ? (extent + step) / length : 0)
        }

        let covered = scored.filter { $0.coverage >= minimumCoverage }
        if !covered.isEmpty { return covered.map(\.hit) }
        return scored.max { $0.coverage < $1.coverage }.map { [$0.hit] } ?? []
    }

    /// Joins hits into a clean phrase in reading order.
    ///
    /// With `yAxisUp` (PDF space) rows are read from the highest y downward;
    /// set it to `false` for top-left-origin image coordinates.
    public static func extractPhrase(from hits: [WordHit], yAxisUp: Bool = true) -> String? {
        let unique = deduplicated(hits)
        guard !unique.isEmpty else { return nil }

        let words = readingOrder(unique, yAxisUp: yAxisUp)
            .flatMap { $0 }
            .map { cleanWord($0.word) }
            .filter { !$0.isEmpty }

        guard !words.isEmpty else { return nil }
        return words.joined(separator: " ")
    }

    /// Returns the newest highlight under `point`.
    public static func hitTest(
        point: StrokePoint,
        in highlights: [FreehandHighlight],
        padding: Double = 8.0
    ) -> FreehandHighlight? {
        highlights
            .filter { highlight in
                let stroke = highlight.stroke
                guard stroke.boundingBox().expanded(by: padding).contains(point) else {
                    return false
                }
                let threshold = padding + stroke.lineWidth / 2
                return distanceSquared(from: point, to: stroke.points) <= threshold * threshold
            }
            .max { $0.createdAt < $1.createdAt }
    }

    // MARK: - Reading order

    private static func deduplicated(_ hits: [WordHit]) -> [WordHit] {
        var kept: [WordHit] = []
        for hit in hits {
            let isDuplicate = kept.contains { existing in
                if existing.rect == hit.rect { return true }
                let smallerArea = min(existing.rect.area, hit.rect.area)
                guard smallerArea > 0 else { return false }
                return existing.rect.intersectionArea(with: hit.rect) / smallerArea >= 0.5
            }
            if !isDuplicate {
                kept.append(hit)
            }
        }
        return kept
    }

    private static func readingOrder(_ hits: [WordHit], yAxisUp: Bool) -> [[WordHit]] {
        let sorted = hits.sorted { lhs, rhs in
            let lhsY = lhs.rect.y + lhs.rect.height / 2
            let rhsY = rhs.rect.y + rhs.rect.height / 2
            if lhsY == rhsY { return lhs.rect.x < rhs.rect.x }
            return yAxisUp ? lhsY > rhsY : lhsY < rhsY
        }

        var rows: [[WordHit]] = []
        for hit in sorted {
            if let last = rows.last?.last, verticallyAligned(last.rect, hit.rect) {
                rows[rows.count - 1].append(hit)
            } else {
                rows.append([hit])
            }
        }
        return rows.map { $0.sorted { $0.rect.x < $1.rect.x } }
    }

    private static func verticallyAligned(_ lhs: HighlightRect, _ rhs: HighlightRect) -> Bool {
        let overlap = min(lhs.y + lhs.height, rhs.y + rhs.height) - max(lhs.y, rhs.y)
        let smallerHeight = min(lhs.height, rhs.height)
        guard smallerHeight > 0 else { return abs(lhs.y - rhs.y) <= 1 }
        return overlap / smallerHeight >= 0.5
    }

    private static func cleanWord(_ word: String) -> String {
        word.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
    }

    // MARK: - Geometry

    private static func distanceSquared(from point: StrokePoint, to polyline: [StrokePoint]) -> Double {
        guard let first = polyline.first else { return .infinity }
        guard polyline.count > 1 else { return squaredDistance(point, first) }

        var best = Double.infinity
        for (start, end) in zip(polyline, polyline.dropFirst()) {
            best = min(best, squaredDistance(from: point, toSegment: start, end))
        }
        return best
    }

    private static func squaredDistance(_ lhs: StrokePoint, _ rhs: StrokePoint) -> Double {
        let dx = lhs.x - rhs.x
        let dy = lhs.y - rhs.y
        return dx * dx + dy * dy
    }

    private static func squaredDistance(
        from point: StrokePoint,
        toSegment start: StrokePoint,
        _ end: StrokePoint
    ) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return squaredDistance(point, start) }

        let projection = ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared
        let t = min(1, max(0, projection))
        let closest = StrokePoint(x: start.x + t * dx, y: start.y + t * dy)
        return squaredDistance(point, closest)
    }
}
