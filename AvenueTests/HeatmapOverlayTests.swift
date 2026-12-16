//
//  HeatmapOverlayTests.swift
//  AvenueTests
//

import XCTest
import MapKit
import CoreGPX
@testable import Avenue

class HeatmapOverlayTests: XCTestCase {

    /// Deterministic generator so failures are reproducible.
    struct LCG: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    private func points(count: Int, in rect: MKMapRect, seed: UInt64 = 1) -> [MKMapPoint] {
        var rng = LCG(state: seed)
        return (0..<count).map { _ in
            MKMapPoint(x: Double.random(in: rect.minX..<rect.maxX, using: &rng),
                       y: Double.random(in: rect.minY..<rect.maxY, using: &rng))
        }
    }

    private func collect(_ overlay: HeatmapOverlay, _ rect: MKMapRect) -> [MKMapPoint] {
        var out: [MKMapPoint] = []
        overlay.forEachPoint(in: rect) { out.append($0) }
        return out
    }

    private func key(_ p: MKMapPoint) -> [Double] { [p.x, p.y] }

    private func sortedKeys(_ pts: [MKMapPoint]) -> [[Double]] {
        pts.map(key).sorted { $0[0] != $1[0] ? $0[0] < $1[0] : $0[1] < $1[1] }
    }

    func testEmptyOverlay() {
        let overlay = HeatmapOverlay(points: [])
        XCTAssertEqual(overlay.pointCount, 0)
        XCTAssertTrue(overlay.pointBounds.isNull)
        XCTAssertTrue(collect(overlay, .world).isEmpty)
    }

    func testSinglePoint() {
        let p = MKMapPoint(x: 1000, y: 2000)
        let overlay = HeatmapOverlay(points: [p])
        XCTAssertEqual(collect(overlay, .world).count, 1)
        XCTAssertEqual(collect(overlay, MKMapRect(x: 999, y: 1999, width: 2, height: 2)).count, 1)
        XCTAssertEqual(collect(overlay, MKMapRect(x: 0, y: 0, width: 10, height: 10)).count, 0)
    }

    func testStraightLineAndDuplicates() {
        let pts = (0..<100).map { _ in MKMapPoint(x: 500, y: 500) } + (0..<50).map { MKMapPoint(x: 500, y: 500 + Double($0)) }
        let overlay = HeatmapOverlay(points: pts)
        XCTAssertEqual(collect(overlay, .world).count, 150)
        XCTAssertEqual(collect(overlay, MKMapRect(x: 499, y: 499, width: 2, height: 2)).count, 101 + 0)
    }

    func testWholeWorldQueryReturnsEverything() {
        let area = MKMapRect(x: 1e6, y: 2e6, width: 5e5, height: 3e5)
        let pts = points(count: 5000, in: area)
        let overlay = HeatmapOverlay(points: pts)
        XCTAssertEqual(overlay.pointCount, 5000)
        XCTAssertEqual(sortedKeys(collect(overlay, .world)), sortedKeys(pts))
    }

    func testQueriesMatchBruteForce() {
        let area = MKMapRect(x: 1e6, y: 2e6, width: 5e5, height: 3e5)
        let pts = points(count: 20000, in: area)
        let overlay = HeatmapOverlay(points: pts)
        var rng = LCG(state: 42)
        for _ in 0..<200 {
            // Queries that partly or entirely miss the data, as well as ones inside it.
            let rect = MKMapRect(x: Double.random(in: 0.9e6..<1.6e6, using: &rng),
                                 y: Double.random(in: 1.9e6..<2.4e6, using: &rng),
                                 width: Double.random(in: 1..<3e5, using: &rng),
                                 height: Double.random(in: 1..<3e5, using: &rng))
            let expected = pts.filter { $0.x >= rect.minX && $0.x < rect.maxX && $0.y >= rect.minY && $0.y < rect.maxY }
            XCTAssertEqual(sortedKeys(collect(overlay, rect)), sortedKeys(expected))
        }
    }

    func testQueryOutsideBoundsIsEmpty() {
        let area = MKMapRect(x: 1e6, y: 1e6, width: 1e5, height: 1e5)
        let overlay = HeatmapOverlay(points: points(count: 1000, in: area))
        XCTAssertTrue(collect(overlay, MKMapRect(x: 0, y: 0, width: 1e5, height: 1e5)).isEmpty)
        XCTAssertTrue(collect(overlay, MKMapRect(x: 5e6, y: 5e6, width: 1e5, height: 1e5)).isEmpty)
    }

    func testBoundsAndWorldRect() {
        let overlay = HeatmapOverlay(points: [MKMapPoint(x: 10, y: 20), MKMapPoint(x: 30, y: 60)])
        XCTAssertEqual(overlay.pointBounds.minX, 10)
        XCTAssertEqual(overlay.pointBounds.maxX, 30)
        XCTAssertEqual(overlay.pointBounds.minY, 20)
        XCTAssertEqual(overlay.pointBounds.maxY, 60)
        XCTAssertTrue(MKMapRectEqualToRect(overlay.boundingMapRect, .world))
    }
}

// MARK: - Interpolation

extension HeatmapOverlayTests {

    /// A point `meters` east of `origin`, measured with MapKit's own distance.
    private func east(of origin: MKMapPoint, meters: Double) -> MKMapPoint {
        var p = MKMapPoint(x: origin.x + meters, y: origin.y)
        // Correct for the Mercator scale at this latitude.
        p.x = origin.x + (p.x - origin.x) * (meters / origin.distance(to: p))
        return p
    }

    private var tokyo: MKMapPoint { MKMapPoint(CLLocationCoordinate2D(latitude: 35.68, longitude: 139.76)) }
    private var options: HeatmapOverlay.Interpolation { .init(maxGapMeters: 200, spacingMeters: 3, maxPoints: 1_000_000) }

    func testNoInterpolationForShortGaps() {
        let seg = [tokyo, east(of: tokyo, meters: 2.5)]
        XCTAssertEqual(HeatmapOverlay.interpolated([seg], options).count, 2)
    }

    func testInterpolatesEvenlyAlongTheLine() {
        let end = east(of: tokyo, meters: 30)
        let out = HeatmapOverlay.interpolated([[tokyo, end]], options)
        XCTAssertEqual(out.count, 2 + 9)            // 30 m at 3 m spacing: 9 interior points
        XCTAssertEqual(out.first!.x, tokyo.x); XCTAssertEqual(out.last!.x, end.x)
        for i in 1..<out.count {
            XCTAssertEqual(out[i - 1].distance(to: out[i]), 3, accuracy: 0.05)
            XCTAssertEqual(out[i].y, tokyo.y, accuracy: 1e-9)
        }
    }

    func testLargeGapsAreNotBridged() {
        let seg = [tokyo, east(of: tokyo, meters: 500)]
        XCTAssertEqual(HeatmapOverlay.interpolated([seg], options).count, 2)
    }

    func testSegmentsAreNotJoined() {
        let a = [tokyo, east(of: tokyo, meters: 1)]
        let b = [east(of: tokyo, meters: 50), east(of: tokyo, meters: 51)]
        XCTAssertEqual(HeatmapOverlay.interpolated([a, b], options).count, 4)
    }

    func testOriginalsKeptInOrderAndEmptyInputs() {
        let seg = [tokyo, east(of: tokyo, meters: 10), east(of: tokyo, meters: 400), east(of: tokyo, meters: 405)]
        let out = HeatmapOverlay.interpolated([seg, []], options)
        for p in seg { XCTAssertTrue(out.contains { $0.x == p.x && $0.y == p.y }) }
        let positions = seg.map { p in out.firstIndex { $0.x == p.x && $0.y == p.y }! }
        XCTAssertEqual(positions, positions.sorted())
        XCTAssertTrue(HeatmapOverlay.interpolated([], options).isEmpty)
    }

    func testPointBudgetIsRespected() {
        // 10 km of 150 m hops would need ~3300 extra points at 3 m spacing.
        let seg = (0...66).map { east(of: tokyo, meters: Double($0) * 150) }
        let tight = HeatmapOverlay.Interpolation(maxGapMeters: 200, spacingMeters: 3, maxPoints: 500)
        let out = HeatmapOverlay.interpolated([seg], tight)
        XCTAssertLessThanOrEqual(out.count, 500)
        XCTAssertGreaterThanOrEqual(out.count, seg.count)
        // A budget below the number of originals adds nothing.
        let none = HeatmapOverlay.Interpolation(maxGapMeters: 200, spacingMeters: 3, maxPoints: 10)
        XCTAssertEqual(HeatmapOverlay.interpolated([seg], none).count, seg.count)
    }

    func testGPXInitJoinsTrackPointsButNotSegments() {
        let root = GPXRoot(creator: "test")
        let track = GPXTrack()
        for lons in [[139.7600, 139.7604], [139.7700, 139.7704]] {   // ~36 m apart within each segment
            let seg = GPXTrackSegment()
            for lon in lons { seg.add(trackpoint: GPXTrackPoint(latitude: 35.68, longitude: lon)) }
            track.add(trackSegment: seg)
        }
        root.add(track: track)
        XCTAssertEqual(HeatmapOverlay(gpx: root, interpolation: nil).pointCount, 4)
        let joined = HeatmapOverlay(gpx: root).pointCount
        XCTAssertGreaterThan(joined, 4 + 2 * 8)
        XCTAssertLessThan(joined, 4 + 2 * 16)   // nothing added across the ~900 m between segments
    }

    func testInterpolationPerformance() {
        // About 1.2M points after interpolation from 200k fixes 18 m apart.
        let seg = (0..<200_000).map { east(of: tokyo, meters: Double($0) * 18) }
        let big = HeatmapOverlay.Interpolation(maxGapMeters: 200, spacingMeters: 3, maxPoints: 4_000_000)
        measure { _ = HeatmapOverlay.interpolated([seg], big) }
    }
}
