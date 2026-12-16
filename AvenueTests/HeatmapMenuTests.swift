//
//  HeatmapMenuTests.swift
//  AvenueTests
//

import XCTest
import Cocoa
@testable import Avenue

class HeatmapMenuTests: XCTestCase {

    private var saved = false

    override func setUp() {
        saved = Preferences.shared.heatmapEnabled
    }

    override func tearDown() {
        Preferences.shared.heatmapEnabled = saved
    }

    func testActionTogglesPreferenceAndNotifies() {
        Preferences.shared.heatmapEnabled = false
        let notified = expectation(forNotification: .heatmapSettingDidChange, object: nil)
        AppDelegate().toggleHeatmapClicked(nil)
        wait(for: [notified], timeout: 1)
        XCTAssertTrue(Preferences.shared.heatmapEnabled)
        AppDelegate().toggleHeatmapClicked(nil)
        XCTAssertFalse(Preferences.shared.heatmapEnabled)
    }

    func testCheckmarkFollowsPreference() {
        let delegate = AppDelegate()
        let item = NSMenuItem(title: "Heatmap", action: #selector(AppDelegate.toggleHeatmapClicked(_:)), keyEquivalent: "")
        Preferences.shared.heatmapEnabled = true
        XCTAssertTrue(delegate.validateMenuItem(item))
        XCTAssertEqual(item.state, .on)
        Preferences.shared.heatmapEnabled = false
        XCTAssertTrue(delegate.validateMenuItem(item))
        XCTAssertEqual(item.state, .off)
    }

    func testOtherItemsAreLeftAlone() {
        let item = NSMenuItem(title: "Other", action: #selector(AppDelegate.fileAnIssue(_:)), keyEquivalent: "")
        item.state = .mixed
        XCTAssertTrue(AppDelegate().validateMenuItem(item))
        XCTAssertEqual(item.state, .mixed)
    }
}
