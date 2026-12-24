import Foundation
import Testing
import HighlightCore

@Suite("StrokeWordExtractor")
struct StrokeWordExtractorTests {
    @Test func sampleCenterlineKeepsEndpointsAndApproximatesStepSpacing() {
        let points = [StrokePoint(x: 0, y: 0), StrokePoint(x: 12, y: 0)]

        let samples = StrokeWordExtractor.sampleCenterline(points: points, step: 5)

        #expect(samples.first == points.first)
        #expect(samples.last == points.last)
        #expect(samples.count == 4)
        for (start, end) in zip(samples, samples.dropFirst()) {
            #expect(hypot(end.x - start.x, end.y - start.y) <= 5.0 + 1e-9)
        }
    }

    @Test func sampleCenterlineHandlesDegenerateInput() {
        let single = [StrokePoint(x: 1, y: 2)]
        #expect(StrokeWordExtractor.sampleCenterline(points: single) == single)

        let stationary = [StrokePoint(x: 3, y: 4), StrokePoint(x: 3, y: 4)]
        #expect(StrokeWordExtractor.sampleCenterline(points: stationary) == [stationary[0]])
    }

    @Test func verticalFallbackOffsets() {
        #expect(StrokeWordExtractor.verticalFallbackOffsets() == [0, 6, -6])
        #expect(StrokeWordExtractor.verticalFallbackOffsets(tolerance: 10) == [0, 10, -10])
    }

    @Test func extractPhraseDeduplicatesSortsAndTrimsOuterPunctuation() {
        let hits = [
            WordHit(word: "world.\"", rect: HighlightRect(x: 95, y: 100, width: 40, height: 10)),
            WordHit(word: "\"Hello", rect: HighlightRect(x: 50, y: 100, width: 40, height: 10)),
            WordHit(word: "well-known", rect: HighlightRect(x: 95, y: 80, width: 50, height: 10)),
            WordHit(word: "don't", rect: HighlightRect(x: 50, y: 80, width: 40, height: 10)),
            // Heavily overlaps the first hit, so deduplication keeps the earlier one.
            WordHit(word: "IGNORED", rect: HighlightRect(x: 96, y: 101, width: 40, height: 10))
        ]

        #expect(StrokeWordExtractor.extractPhrase(from: hits) == "Hello world don't well-known")
        #expect(
            StrokeWordExtractor.extractPhrase(from: hits, yAxisUp: false)
                == "don't well-known Hello world"
        )
        #expect(StrokeWordExtractor.extractPhrase(from: []) == nil)
    }

    @Test func coveredHitsDropsNeighboursTouchedByOvershoot() {
        let hits = [
            WordHit(word: "the", rect: HighlightRect(x: 0, y: 0, width: 20, height: 10)),
            WordHit(word: "ancient", rect: HighlightRect(x: 25, y: 0, width: 50, height: 10)),
            WordHit(word: "city", rect: HighlightRect(x: 80, y: 0, width: 25, height: 10))
        ]
        func words(from startX: Double, to endX: Double) -> [String] {
            let samples = StrokeWordExtractor.sampleCenterline(
                points: [StrokePoint(x: startX, y: 5), StrokePoint(x: endX, y: 5)],
                step: 2
            )
            return StrokeWordExtractor.coveredHits(hits, samples: samples, step: 2).map(\.word)
        }

        #expect(words(from: 17, to: 83) == ["ancient"])
        #expect(words(from: 2, to: 74) == ["the", "ancient"])
        // A short dab still selects the word under it.
        #expect(words(from: 45, to: 47) == ["ancient"])
        #expect(StrokeWordExtractor.coveredHits([], samples: []).isEmpty)
    }

    @Test func hitTestReturnsMostRecentMatchOrNil() {
        let stroke = HighlightStroke(
            points: [StrokePoint(x: 0, y: 0), StrokePoint(x: 100, y: 0)],
            lineWidth: 16
        )
        let older = FreehandHighlight(
            documentID: "doc",
            pageIndex: 0,
            stroke: stroke,
            extractedText: "older",
            color: .yellow,
            createdAt: Date(timeIntervalSince1970: 100)
        )
        let newer = FreehandHighlight(
            documentID: "doc",
            pageIndex: 0,
            stroke: stroke,
            extractedText: "newer",
            color: .green,
            createdAt: Date(timeIntervalSince1970: 200)
        )

        let hit = StrokeWordExtractor.hitTest(
            point: StrokePoint(x: 50, y: 2),
            in: [older, newer],
            padding: 8
        )
        #expect(hit?.id == newer.id)
        #expect(
            StrokeWordExtractor.hitTest(
                point: StrokePoint(x: 500, y: 500),
                in: [older, newer],
                padding: 8
            ) == nil
        )
    }
}
