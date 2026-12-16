//
//  HeatmapPerformanceTests.swift
//  AvenueTests
//
//  Timing of the heatmap pipeline on a large synthetic location log. Skipped unless
//  AVENUE_PERF=1 is set; timings are only meaningful in an optimised build:
//
//    AVENUE_PERF=1 xcodebuild test -configuration Release ENABLE_TESTABILITY=YES ...
//

import XCTest
import MapKit
@testable import Avenue

class HeatmapPerformanceTests: XCTestCase {

    /// Roughly a multi-year log of someone commuting between a few dozen places: many repeated
    /// routes, jittery fixes every 10-30 m, one long segment.
    static func syntheticLog(fixes: Int) -> [MKMapPoint] {
        var rng = HeatmapOverlayTests.LCG(state: 99)
        let center = MKMapPoint(CLLocationCoordinate2D(latitude: 35.68, longitude: 139.76))
        let metersPerPoint = MKMetersPerMapPointAtLatitude(35.68)
        func place() -> MKMapPoint {
            MKMapPoint(x: center.x + Double.random(in: -15_000...15_000, using: &rng) / metersPerPoint,
                       y: center.y + Double.random(in: -15_000...15_000, using: &rng) / metersPerPoint)
        }
        let hubs = (0..<30).map { _ in place() }
        var out: [MKMapPoint] = []
        out.reserveCapacity(fixes)
        var at = hubs[0]
        while out.count < fixes {
            let target = hubs[Int.random(in: 0..<hubs.count, using: &rng)]
            let dx = target.x - at.x, dy = target.y - at.y
            let steps = max(Int(hypot(dx, dy) * metersPerPoint / 20), 1)
            for i in 1...steps where out.count < fixes {
                let t = Double(i) / Double(steps)
                out.append(MKMapPoint(x: at.x + dx * t + Double.random(in: -10...10, using: &rng) / metersPerPoint,
                                      y: at.y + dy * t + Double.random(in: -10...10, using: &rng) / metersPerPoint))
            }
            at = target
        }
        return out
    }

    private func time(_ label: String, _ block: () -> Void) {
        let start = CFAbsoluteTimeGetCurrent()
        block()
        print(String(format: "PERF %@: %.0f ms", label, (CFAbsoluteTimeGetCurrent() - start) * 1000))
    }

    func testPipelineTimings() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AVENUE_PERF"] == "1", "set AVENUE_PERF=1")
        let fixes = Self.syntheticLog(fixes: 200_000)
        var points: [MKMapPoint] = []
        time("interpolate 200k fixes") { points = HeatmapOverlay.interpolated([fixes], .standard) }
        print("PERF points after interpolation: \(points.count)")
        var overlay = HeatmapOverlay(points: [])
        time("build overlay index (\(points.count) pts)") { overlay = HeatmapOverlay(points: points) }

        let settings = HeatmapSettings(ramp: .blueToRed, radius: 8, intensity: 0.5)
        // zoomScale for web-style zoom level z is about 2^(z-20).
        for z in [8, 11, 14, 17, 19] {
            let zoomScale = MKZoomScale(pow(2.0, Double(z - 20)))
            let renderer = HeatmapRenderer(overlay: overlay, settings: settings)
            time("z\(z) reference count") { _ = renderer.reference(for: zoomScale) }
            // A 256-point tile over the middle of the data, and an empty one far away.
            let tileSize = 256 / Double(zoomScale)
            let mid = MKMapPoint(x: overlay.pointBounds.midX, y: overlay.pointBounds.midY)
            let rect = MKMapRect(x: mid.x - tileSize / 2, y: mid.y - tileSize / 2, width: tileSize, height: tileSize)
            var pixels = 0
            time("z\(z) one tile (reference cached)") {
                pixels = renderer.makeTilePixels(mapRect: rect, zoomScale: zoomScale)?.pixels.count ?? 0
            }
            print("PERF z\(z) tile bytes: \(pixels)")
        }
    }

    /// Share of visible pixels per opacity band, for judging how much of a dense map saturates.
    func testColourDistribution() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AVENUE_PERF"] == "1", "set AVENUE_PERF=1")
        let overlay = HeatmapOverlay(points: HeatmapOverlay.interpolated([Self.syntheticLog(fixes: 200_000)], .standard))
        for intensity in [0.25, 0.5] {
            let renderer = HeatmapRenderer(overlay: overlay, settings: HeatmapSettings(ramp: .blueToRed, radius: 8, intensity: intensity))
            for z in [11, 13, 15] {
                let zoomScale = MKZoomScale(pow(2.0, Double(z - 20)))
                // 4 x 4 tiles around the densest part of the data, like a window's worth.
                let tileSize = 256 / Double(zoomScale)
                var bands = [Int](repeating: 0, count: 5)   // alpha < 64, <128, <192, <250, >= 250 (red)
                var visible = 0
                for ty in -2..<2 { for tx in -2..<2 {
                    let rect = MKMapRect(x: overlay.pointBounds.midX + Double(tx) * tileSize,
                                         y: overlay.pointBounds.midY + Double(ty) * tileSize, width: tileSize, height: tileSize)
                    guard let tile = renderer.makeTilePixels(mapRect: rect, zoomScale: zoomScale) else { continue }
                    for i in stride(from: 3, to: tile.pixels.count, by: 4) where tile.pixels[i] > 0 {
                        let a = Int(tile.pixels[i]); visible += 1
                        bands[a < 64 ? 0 : a < 128 ? 1 : a < 192 ? 2 : a < 250 ? 3 : 4] += 1
                    }
                } }
                guard visible > 0 else { print("PERF intensity \(intensity) z\(z): nothing visible"); continue }
                let pct = bands.map { String(format: "%.0f%%", Double($0) * 100 / Double(visible)) }
                print("PERF intensity \(intensity) z\(z): visible=\(visible) faint/low/mid/high/saturated = \(pct.joined(separator: " / "))")
            }
        }
    }
}
