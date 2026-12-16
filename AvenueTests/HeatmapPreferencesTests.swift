//
//  HeatmapPreferencesTests.swift
//  AvenueTests
//

import XCTest
import Cocoa
@testable import Avenue

class HeatmapPreferencesTests: XCTestCase {

    private var saved: (Bool, Int, Double, Double)!

    override func setUp() {
        let p = Preferences.shared
        saved = (p.heatmapEnabled, p.heatmapRampIndex, p.heatmapRadius, p.heatmapIntensity)
    }

    override func tearDown() {
        let p = Preferences.shared
        p.heatmapEnabled = saved.0
        p.heatmapRampIndex = saved.1
        p.heatmapRadius = saved.2
        p.heatmapIntensity = saved.3
    }

    func testControlsReflectPreferences() {
        let p = Preferences.shared
        p.heatmapEnabled = true; p.heatmapRampIndex = 1; p.heatmapRadius = 20; p.heatmapIntensity = 0.25
        let box = HeatmapPreferencesBox()
        XCTAssertEqual(box.enabledCheckBox.state, .on)
        XCTAssertEqual(box.rampPopUp.selectedItem?.tag, 1)
        XCTAssertEqual(box.radiusSlider.doubleValue, 20)
        XCTAssertEqual(box.radiusLabel.stringValue, "20 pt")
        XCTAssertEqual(box.intensitySlider.doubleValue, 0.25)
        XCTAssertTrue(box.rampPopUp.isEnabled && box.radiusSlider.isEnabled && box.intensitySlider.isEnabled)
    }

    func testOptionsAreDisabledWhileHeatmapIsOff() {
        Preferences.shared.heatmapEnabled = false
        let box = HeatmapPreferencesBox()
        XCTAssertEqual(box.enabledCheckBox.state, .off)
        XCTAssertFalse(box.rampPopUp.isEnabled)
        XCTAssertFalse(box.radiusSlider.isEnabled)
        XCTAssertFalse(box.intensitySlider.isEnabled)
    }

    func testPopUpListsEveryRampInOrder() {
        let box = HeatmapPreferencesBox()
        XCTAssertEqual(box.rampPopUp.itemTitles, HeatmapColorRamp.allCases.map { $0.displayName })
        XCTAssertEqual(box.rampPopUp.itemArray.map { $0.tag }, HeatmapColorRamp.allCases.map { $0.rawValue })
    }

    func testUserChangesWritePreferencesAndNotify() {
        Preferences.shared.heatmapEnabled = false
        let box = HeatmapPreferencesBox()

        let notified = expectation(forNotification: .heatmapSettingDidChange, object: nil)
        notified.expectedFulfillmentCount = 4
        box.enabledCheckBox.performClick(nil)
        XCTAssertTrue(Preferences.shared.heatmapEnabled)
        XCTAssertTrue(box.radiusSlider.isEnabled)   // enabling unlocks the other controls

        box.rampPopUp.selectItem(withTag: HeatmapColorRamp.monochrome.rawValue)
        _ = box.rampPopUp.target?.perform(box.rampPopUp.action, with: box.rampPopUp)
        XCTAssertEqual(Preferences.shared.heatmapRampIndex, HeatmapColorRamp.monochrome.rawValue)

        box.radiusSlider.doubleValue = 30
        _ = box.radiusSlider.target?.perform(box.radiusSlider.action, with: box.radiusSlider)
        XCTAssertEqual(Preferences.shared.heatmapRadius, 30)
        XCTAssertEqual(box.radiusLabel.stringValue, "30 pt")

        box.intensitySlider.doubleValue = 0.9
        _ = box.intensitySlider.target?.perform(box.intensitySlider.action, with: box.intensitySlider)
        XCTAssertEqual(Preferences.shared.heatmapIntensity, 0.9)
        wait(for: [notified], timeout: 1)
    }

    func testSlidersOnlyReportWhenReleased() {
        let box = HeatmapPreferencesBox()
        XCTAssertFalse(box.radiusSlider.isContinuous)
        XCTAssertFalse(box.intensitySlider.isContinuous)
    }

    func testFollowsChangesMadeElsewhere() {
        Preferences.shared.heatmapEnabled = false
        let box = HeatmapPreferencesBox()
        Preferences.shared.heatmapEnabled = true     // e.g. View > Heatmap
        XCTAssertEqual(box.enabledCheckBox.state, .on)
        XCTAssertTrue(box.radiusSlider.isEnabled)
    }

    func testPreferencesWindowContentIsInstalledBelowTheOtherSettings() throws {
        let storyboard = NSStoryboard(name: "Main", bundle: Bundle(for: PreferenceViewController.self))
        let controller = try XCTUnwrap(storyboard.instantiateController(withIdentifier: "PreferencesViewController") as? PreferenceViewController)
        _ = controller.view
        let box = try XCTUnwrap(controller.heatmapBox)
        XCTAssertTrue(box.isDescendant(of: controller.view))
        controller.view.layoutSubtreeIfNeeded()
        // The box sits inside the view and does not overlap the other boxes.
        XCTAssertTrue(controller.view.bounds.contains(box.frame), "\(box.frame) outside \(controller.view.bounds)")
        for sibling in controller.view.subviews where sibling !== box {
            XCTAssertFalse(sibling.frame.intersects(box.frame), "overlaps \(sibling)")
        }
    }
}
