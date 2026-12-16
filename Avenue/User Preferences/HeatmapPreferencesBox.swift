//
//  HeatmapPreferencesBox.swift
//  Avenue
//
//  The heatmap section of the Preferences window, built in code.
//

import Cocoa

/// Controls for heatmap rendering: on/off, colour ramp, radius and intensity.
/// Reads from and writes to `Preferences`, and follows changes made elsewhere
/// (for example the View > Heatmap menu item) while it is on screen.
final class HeatmapPreferencesBox: NSBox {

    let preferences: Preferences

    let enabledCheckBox: NSButton
    let rampPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let radiusSlider: NSSlider
    let radiusLabel = NSTextField(labelWithString: "")
    let intensitySlider: NSSlider

    init(preferences: Preferences = .shared) {
        self.preferences = preferences
        enabledCheckBox = NSButton(checkboxWithTitle: "Show tracks as a heatmap", target: nil, action: nil)
        radiusSlider = NSSlider(value: 8, minValue: 1, maxValue: 50, target: nil, action: nil)
        intensitySlider = NSSlider(value: 0.5, minValue: 0, maxValue: 1, target: nil, action: nil)
        super.init(frame: .zero)

        titlePosition = .noTitle
        translatesAutoresizingMaskIntoConstraints = false

        enabledCheckBox.target = self
        enabledCheckBox.action = #selector(enabledChanged(_:))

        for ramp in HeatmapColorRamp.allCases {
            rampPopUp.addItem(withTitle: ramp.displayName)
            rampPopUp.lastItem?.tag = ramp.rawValue
        }
        rampPopUp.target = self
        rampPopUp.action = #selector(rampChanged(_:))

        // Only report when the slider is released: every change rebuilds the heatmap.
        radiusSlider.isContinuous = false
        radiusSlider.target = self
        radiusSlider.action = #selector(radiusChanged(_:))
        intensitySlider.isContinuous = false
        intensitySlider.target = self
        intensitySlider.action = #selector(intensityChanged(_:))

        radiusLabel.alignment = .right
        radiusLabel.widthAnchor.constraint(equalToConstant: 44).isActive = true
        radiusSlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
        intensitySlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true

        let stack = NSStackView(views: [
            enabledCheckBox,
            row("Color:", [rampPopUp]),
            row("Radius:", [radiusSlider, radiusLabel]),
            row("Intensity:", [intensitySlider]),
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView?.addSubview(stack)
        if let content = contentView {
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 29),
                content.trailingAnchor.constraint(greaterThanOrEqualTo: stack.trailingAnchor, constant: 29),
                stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
                content.bottomAnchor.constraint(equalTo: stack.bottomAnchor, constant: 20),
            ])
        }

        NotificationCenter.default.addObserver(self, selector: #selector(preferencesChanged(_:)),
                                               name: .heatmapSettingDidChange, object: nil)
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("HeatmapPreferencesBox is created in code")
    }

    private func row(_ title: String, _ controls: [NSView]) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 70).isActive = true
        let row = NSStackView(views: [label] + controls)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    /// Updates the controls from the preferences, without triggering their actions.
    func refresh() {
        enabledCheckBox.state = preferences.heatmapEnabled ? .on : .off
        rampPopUp.selectItem(withTag: preferences.heatmapRampIndex)
        radiusSlider.doubleValue = preferences.heatmapRadius
        radiusLabel.stringValue = "\(Int(preferences.heatmapRadius.rounded())) pt"
        intensitySlider.doubleValue = preferences.heatmapIntensity
        for control in [rampPopUp, radiusSlider, intensitySlider] as [NSControl] {
            control.isEnabled = preferences.heatmapEnabled
        }
    }

    @objc private func preferencesChanged(_ notification: Notification) {
        refresh()
    }

    @objc private func enabledChanged(_ sender: NSButton) {
        preferences.heatmapEnabled = sender.state == .on
    }

    @objc private func rampChanged(_ sender: NSPopUpButton) {
        preferences.heatmapRampIndex = sender.selectedItem?.tag ?? 0
    }

    @objc private func radiusChanged(_ sender: NSSlider) {
        preferences.heatmapRadius = sender.doubleValue
    }

    @objc private func intensityChanged(_ sender: NSSlider) {
        preferences.heatmapIntensity = sender.doubleValue
    }
}
