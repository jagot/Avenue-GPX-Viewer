//
//  HeatmapRendererTests.swift
//  AvenueTests
//

import XCTest
import MapKit
@testable import Avenue

class HeatmapRendererTests: XCTestCase {

    private let zoomScale: MKZoomScale = 1   // 1 cell per map point keeps the arithmetic simple
    private let settings = HeatmapSettings(ramp: .blueToRed, radius: 4, intensity: 0.5)

    private func alpha(_ t: (width: Int, height: Int, pixels: [UInt8]), _ x: Int, _ y: Int) -> UInt8 {
        t.pixels[(y * t.width + x) * 4 + 3]
    }

    func testEmptyTileReturnsNil() {
        let r = HeatmapRenderer(overlay: HeatmapOverlay(points: [MKMapPoint(x: 5000, y: 5000)]), settings: settings)
        XCTAssertNil(r.makeTilePixels(mapRect: MKMapRect(x: 0, y: 0, width: 64, height: 64), zoomScale: zoomScale))
    }

    func testPointProducesLocalGlow() throws {
        let overlay = HeatmapOverlay(points: [MKMapPoint(x: 32.5, y: 20.5)])
        let r = HeatmapRenderer(overlay: overlay, settings: settings)
        let t = try XCTUnwrap(r.makeTilePixels(mapRect: MKMapRect(x: 0, y: 0, width: 64, height: 64), zoomScale: zoomScale))
        XCTAssertEqual(t.width, 64); XCTAssertEqual(t.height, 64)
        XCTAssertGreaterThan(alpha(t, 32, 20), 0)
        XCTAssertEqual(alpha(t, 32, 20), (0..<64).flatMap { y in (0..<64).map { x in alpha(t, x, y) } }.max())
        XCTAssertEqual(alpha(t, 5, 55), 0)
        // Row 0 is north: the point is nearer the top than the bottom.
        XCTAssertGreaterThan(alpha(t, 32, 18), alpha(t, 32, 50))
    }

    func testDenserAreaIsHotter() throws {
        var pts = [MKMapPoint(x: 10.5, y: 32.5)]
        pts += (0..<50).map { _ in MKMapPoint(x: 50.5, y: 32.5) }
        let r = HeatmapRenderer(overlay: HeatmapOverlay(points: pts), settings: settings)
        let t = try XCTUnwrap(r.makeTilePixels(mapRect: MKMapRect(x: 0, y: 0, width: 64, height: 64), zoomScale: zoomScale))
        XCTAssertGreaterThan(alpha(t, 50, 32), alpha(t, 10, 32))
    }

    /// A point on a tile border glows symmetrically around the border cell, so
    /// the last column of the left tile mirrors the second column of the right tile.
    func testGlowCrossesTileBorderSymmetrically() throws {
        let overlay = HeatmapOverlay(points: [MKMapPoint(x: 64.0, y: 32.5)])
        let r = HeatmapRenderer(overlay: overlay, settings: settings)
        let left = try XCTUnwrap(r.makeTilePixels(mapRect: MKMapRect(x: 0, y: 0, width: 64, height: 64), zoomScale: zoomScale))
        let right = try XCTUnwrap(r.makeTilePixels(mapRect: MKMapRect(x: 64, y: 0, width: 64, height: 64), zoomScale: zoomScale))
        for y in 0..<64 {
            XCTAssertEqual(alpha(left, 63, y), alpha(right, 1, y), "row \(y)")
        }
        XCTAssertGreaterThan(alpha(left, 63, 32), 0)
        XCTAssertGreaterThan(alpha(right, 0, 32), 0)
    }

    func testTilesMatchAWholeRender() throws {
        var rng = HeatmapOverlayTests.LCG(state: 7)
        let pts = (0..<300).map { _ in MKMapPoint(x: Double.random(in: 40..<90, using: &rng), y: Double.random(in: 10..<50, using: &rng)) }
        let r = HeatmapRenderer(overlay: HeatmapOverlay(points: pts), settings: settings)
        let whole = try XCTUnwrap(r.makeTilePixels(mapRect: MKMapRect(x: 0, y: 0, width: 128, height: 64), zoomScale: zoomScale))
        let right = try XCTUnwrap(r.makeTilePixels(mapRect: MKMapRect(x: 64, y: 0, width: 64, height: 64), zoomScale: zoomScale))
        for y in 0..<64 {
            for x in 0..<64 {
                XCTAssertEqual(alpha(whole, 64 + x, y), alpha(right, x, y), "(\(x),\(y))")
            }
        }
    }

    func testOversizedTileIsRejected() {
        let r = HeatmapRenderer(overlay: HeatmapOverlay(points: [MKMapPoint(x: 1, y: 1)]), settings: settings)
        XCTAssertNil(r.makeTilePixels(mapRect: MKMapRect(x: 0, y: 0, width: 5000, height: 5000), zoomScale: zoomScale))
    }

    func testDrawDoesNotCrashAndPaintsPixels() {
        let overlay = HeatmapOverlay(points: [MKMapPoint(x: 32.5, y: 32.5)])
        let r = HeatmapRenderer(overlay: overlay, settings: settings)
        let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let rect = r.rect(for: MKMapRect(x: 0, y: 0, width: 64, height: 64))
        ctx.translateBy(x: 0, y: 64); ctx.scaleBy(x: 1, y: -1)
        ctx.scaleBy(x: 64 / rect.width, y: 64 / rect.height)
        ctx.translateBy(x: -rect.minX, y: -rect.minY)
        r.draw(MKMapRect(x: 0, y: 0, width: 64, height: 64), zoomScale: zoomScale, in: ctx)
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        // bitmap row 0 is the top (north) because we flipped the context.
        XCTAssertGreaterThan(px[(32 * 64 + 32) * 4 + 3], 0)
        XCTAssertEqual(px[(2 * 64 + 2) * 4 + 3], 0)
    }
}
