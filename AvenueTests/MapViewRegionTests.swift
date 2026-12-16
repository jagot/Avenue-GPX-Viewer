//
//  MapViewRegionTests.swift
//  AvenueTests
//

import XCTest
import MapKit
@testable import Avenue

class MapViewRegionTests: XCTestCase {

    private func region(_ lat: Double, _ lon: Double, _ dLat: Double, _ dLon: Double) -> MKCoordinateRegion {
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                           span: MKCoordinateSpan(latitudeDelta: dLat, longitudeDelta: dLon))
    }

    func testOrdinaryRegionIsJustScaled() {
        let r = MapView.paddedRegion(region(35, 139, 2, 4), factor: 1.25)
        XCTAssertEqual(r.span.latitudeDelta, 2.5, accuracy: 1e-12)
        XCTAssertEqual(r.span.longitudeDelta, 5, accuracy: 1e-12)
        XCTAssertEqual(r.center.latitude, 35)
        XCTAssertEqual(r.center.longitude, 139)
    }

    func testNearGlobalSpanIsClampedAndAccepted() {
        // 300° of longitude is valid on its own but 375° once padded: this crashed setRegion.
        let r = MapView.paddedRegion(region(20, 10, 100, 300), factor: 1.25)
        XCTAssertEqual(r.span.longitudeDelta, 360)
        XCTAssertEqual(r.span.latitudeDelta, 125, accuracy: 1e-12)
        let map = MKMapView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        map.setRegion(r, animated: false)   // must not raise
    }

    func testClampsLatitudeSpanAndCenter() {
        let r = MapView.paddedRegion(region(95, -200, 170, 10), factor: 1.25)
        XCTAssertEqual(r.span.latitudeDelta, 180)
        XCTAssertEqual(r.center.latitude, 90)
        XCTAssertEqual(r.center.longitude, -180)
    }

    func testNonFiniteValuesBecomeValid() {
        let r = MapView.paddedRegion(region(.nan, .infinity, .nan, -.infinity), factor: 1.25)
        XCTAssertTrue(CLLocationCoordinate2DIsValid(r.center))
        XCTAssertEqual(r.span.latitudeDelta, 180)
        XCTAssertEqual(r.span.longitudeDelta, 360)
    }

    func testNegativeSpanBecomesZero() {
        let r = MapView.paddedRegion(region(0, 0, -5, -5), factor: 1.25)
        XCTAssertEqual(r.span.latitudeDelta, 0)
        XCTAssertEqual(r.span.longitudeDelta, 0)
    }
}
