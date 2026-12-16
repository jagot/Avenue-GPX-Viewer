//
//  HeatmapColorRampTests.swift
//  AvenueTests
//

import XCTest
@testable import Avenue

class HeatmapColorRampTests: XCTestCase {

    func testLUTSize() {
        for ramp in HeatmapColorRamp.allCases {
            XCTAssertEqual(ramp.makeLUT().count, HeatmapColorRamp.lutSize * 4, "\(ramp)")
        }
    }

    func testZeroDensityIsTransparentAndPeakIsOpaque() {
        for ramp in HeatmapColorRamp.allCases {
            let lut = ramp.makeLUT()
            XCTAssertEqual(lut[3], 0, "\(ramp)")
            XCTAssertEqual(lut[lut.count - 1], 255, "\(ramp)")
        }
    }

    func testAlphaIsMonotonic() {
        for ramp in HeatmapColorRamp.allCases {
            let lut = ramp.makeLUT()
            var previous: UInt8 = 0
            for i in 0..<HeatmapColorRamp.lutSize {
                XCTAssertGreaterThanOrEqual(lut[i * 4 + 3], previous, "\(ramp) at \(i)")
                previous = lut[i * 4 + 3]
            }
        }
    }

    func testColorsArePremultiplied() {
        for ramp in HeatmapColorRamp.allCases {
            let lut = ramp.makeLUT()
            for i in 0..<HeatmapColorRamp.lutSize {
                let a = lut[i * 4 + 3]
                XCTAssertLessThanOrEqual(lut[i * 4], a, "\(ramp) r at \(i)")
                XCTAssertLessThanOrEqual(lut[i * 4 + 1], a, "\(ramp) g at \(i)")
                XCTAssertLessThanOrEqual(lut[i * 4 + 2], a, "\(ramp) b at \(i)")
            }
        }
    }

    func testRawValuesAreStable() {
        XCTAssertEqual(HeatmapColorRamp.blueToRed.rawValue, 0)
        XCTAssertEqual(HeatmapColorRamp.orange.rawValue, 1)
        XCTAssertEqual(HeatmapColorRamp.monochrome.rawValue, 2)
    }
}
