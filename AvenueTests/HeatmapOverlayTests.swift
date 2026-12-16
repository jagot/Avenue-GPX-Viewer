//
//  HeatmapOverlayTests.swift
//  AvenueTests
//

import XCTest
import MapKit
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
