//
//  HeatmapDensityTests.swift
//  AvenueTests
//

import XCTest
import MapKit
@testable import Avenue

class HeatmapDensityTests: XCTestCase {

    private func sum(_ b: [Float]) -> Float { b.reduce(0, +) }

    func testHalfWidthAndPadding() {
        XCTAssertEqual(HeatmapDensity.halfWidth(forRadius: 1), 1)
        XCTAssertEqual(HeatmapDensity.halfWidth(forRadius: 8), 4)
        XCTAssertEqual(HeatmapDensity.halfWidth(forRadius: 50), 25)
        XCTAssertEqual(HeatmapDensity.padding(forHalfWidth: 4), 12)
    }

    func testGain() {
        XCTAssertEqual(HeatmapSettings(ramp: .blueToRed, radius: 8, intensity: 0).gain, 0.25, accuracy: 1e-9)
        XCTAssertEqual(HeatmapSettings(ramp: .blueToRed, radius: 8, intensity: 0.5).gain, 1, accuracy: 1e-9)
        XCTAssertEqual(HeatmapSettings(ramp: .blueToRed, radius: 8, intensity: 1).gain, 4, accuracy: 1e-9)
    }

    func testSplatPlacesPointsInCells() {
        let overlay = HeatmapOverlay(points: [MKMapPoint(x: 10.5, y: 20.5), MKMapPoint(x: 10.9, y: 20.1), MKMapPoint(x: 13.5, y: 22.5)])
        // 1 cell per map point, no padding, 10x10 cells starting at (8, 18).
        let b = HeatmapDensity.splat(overlay: overlay, mapRect: MKMapRect(x: 8, y: 18, width: 10, height: 10),
                                     cellsPerMapPoint: 1, pad: 0, width: 10, height: 10)
        XCTAssertEqual(b[(20 - 18) * 10 + (10 - 8)], 2)
        XCTAssertEqual(b[(22 - 18) * 10 + (13 - 8)], 1)
        XCTAssertEqual(sum(b), 3)
    }

    func testSplatPaddingShiftsCells() {
        let overlay = HeatmapOverlay(points: [MKMapPoint(x: 8.5, y: 18.5), MKMapPoint(x: 6.5, y: 18.5)])
        let b = HeatmapDensity.splat(overlay: overlay, mapRect: MKMapRect(x: 8, y: 18, width: 4, height: 4),
                                     cellsPerMapPoint: 1, pad: 3, width: 10, height: 10)
        XCTAssertEqual(b[3 * 10 + 3], 1)   // first interior cell
        XCTAssertEqual(b[3 * 10 + 1], 1)   // inside the padding
    }

    func testBlurPreservesMassAndIsSymmetric() {
        let w = 41, h = 41
        var b = [Float](repeating: 0, count: w * h)
        b[20 * w + 20] = 1
        let r = HeatmapDensity.boxBlur(b, width: w, height: h, halfWidth: 3)
        XCTAssertEqual(sum(r), 1, accuracy: 1e-4)
        XCTAssertEqual(r[20 * w + 17], r[20 * w + 23], accuracy: 1e-7)
        XCTAssertEqual(r[17 * w + 20], r[23 * w + 20], accuracy: 1e-7)
        XCTAssertEqual(r[20 * w + 20], r.max()!)
    }

    func testBlurExtentIsThreeHalfWidths() {
        let w = 41, h = 41, half = 3
        var b = [Float](repeating: 0, count: w * h)
        b[20 * w + 20] = 1
        let r = HeatmapDensity.boxBlur(b, width: w, height: h, halfWidth: half)
        XCTAssertGreaterThan(r[20 * w + 20 + 3 * half], 0)
        XCTAssertEqual(r[20 * w + 20 + 3 * half + 1], 0, accuracy: 1e-9)
    }

    func testReferenceCount() {
        // 10 points in one cell, 5 single points far apart: sorted counts are [1,1,1,1,1,10].
        var pts = (0..<10).map { _ in MKMapPoint(x: 5, y: 5) }
        for i in 0..<5 { pts.append(MKMapPoint(x: 1000 + Double(i) * 100, y: 1000)) }
        let o = HeatmapOverlay(points: pts)
        XCTAssertEqual(HeatmapDensity.referenceCount(overlay: o, zoomScale: 1, cellSize: 10, percentile: 1), 10)
        XCTAssertEqual(HeatmapDensity.referenceCount(overlay: o, zoomScale: 1, cellSize: 10, percentile: 0.5), 1)
        XCTAssertEqual(HeatmapDensity.referenceCount(overlay: HeatmapOverlay(points: []), zoomScale: 1, cellSize: 10, percentile: 0.95), 1)
    }

    func testColorizeCropsAndMapsDensity() {
        let lut = HeatmapColorRamp.blueToRed.makeLUT()
        // 4x4 buffer, pad 1 => 2x2 output.
        var b = [Float](repeating: 0, count: 16)
        b[1 * 4 + 1] = 0.001   // faint
        b[2 * 4 + 2] = 100     // saturated
        b[0] = 100             // in padding, must be cropped away
        let out = HeatmapDensity.colorize(blurred: b, width: 4, height: 4, pad: 1, reference: 1, area: 1, gain: 1, lut: lut)
        XCTAssertEqual(out.count, 2 * 2 * 4)
        let faintAlpha = out[3], hotAlpha = out[(1 * 2 + 1) * 4 + 3]
        XCTAssertGreaterThan(faintAlpha, 0)
        XCTAssertEqual(hotAlpha, 255)
        XCTAssertEqual(out[(0 * 2 + 1) * 4 + 3], 0)   // empty interior cell
        XCTAssertEqual(Array(out[12..<16]), Array(lut[(256 - 1) * 4..<256 * 4]))
    }

    func testColorizeIsMonotonicInDensity() {
        let lut = HeatmapColorRamp.orange.makeLUT()
        var previous: UInt8 = 0
        for d in stride(from: Float(0.0001), through: 2, by: 0.01) {
            let out = HeatmapDensity.colorize(blurred: [d], width: 1, height: 1, pad: 0, reference: 1, area: 1, gain: 1, lut: lut)
            XCTAssertGreaterThanOrEqual(out[3], previous)
            previous = out[3]
        }
    }
}
