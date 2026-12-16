//
//  HeatmapColorRamp.swift
//  Avenue
//
//  Colour ramps used to map normalised track density to colour.
//

import Foundation

/// A colour ramp for heatmap rendering. Raw values are persisted in
/// `Preferences.heatmapRampIndex`, so do not reorder existing cases.
enum HeatmapColorRamp: Int, CaseIterable {
    case blueToRed = 0
    case orange
    case monochrome

    /// Number of entries in a lookup table.
    static let lutSize = 256

    var displayName: String {
        switch self {
        case .blueToRed: return "Blue to Red"
        case .orange: return "Orange"
        case .monochrome: return "Monochrome"
        }
    }

    /// Colour stops: position in 0...1 and non-premultiplied RGBA in 0...1.
    /// Alpha must be non-decreasing so that sparse areas fade out.
    var stops: [(position: Double, r: Double, g: Double, b: Double, a: Double)] {
        switch self {
        case .blueToRed:
            return [(0.0, 0.0, 0.0, 1.0, 0.0),
                    (0.25, 0.0, 0.6, 1.0, 0.6),
                    (0.5, 0.0, 1.0, 0.3, 0.8),
                    (0.75, 1.0, 1.0, 0.0, 0.9),
                    (1.0, 1.0, 0.0, 0.0, 1.0)]
        case .orange:
            return [(0.0, 0.5, 0.1, 0.0, 0.0),
                    (0.3, 0.9, 0.3, 0.0, 0.6),
                    (0.7, 1.0, 0.65, 0.1, 0.85),
                    (1.0, 1.0, 1.0, 0.8, 1.0)]
        case .monochrome:
            return [(0.0, 1.0, 1.0, 1.0, 0.0),
                    (1.0, 1.0, 1.0, 1.0, 1.0)]
        }
    }

    /// Premultiplied RGBA lookup table with `lutSize` entries, as bytes (r, g, b, a).
    /// Index 0 is zero density (transparent), the last index is peak density.
    func makeLUT() -> [UInt8] {
        let stops = self.stops
        var lut = [UInt8](repeating: 0, count: Self.lutSize * 4)
        for i in 0..<Self.lutSize {
            let t = Double(i) / Double(Self.lutSize - 1)
            var hi = stops.firstIndex(where: { $0.position >= t }) ?? stops.count - 1
            hi = max(hi, 1)
            let lo = hi - 1
            let span = stops[hi].position - stops[lo].position
            let f = span > 0 ? min(max((t - stops[lo].position) / span, 0), 1) : 1
            func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * f }
            let a = mix(stops[lo].a, stops[hi].a)
            let r = mix(stops[lo].r, stops[hi].r) * a
            let g = mix(stops[lo].g, stops[hi].g) * a
            let b = mix(stops[lo].b, stops[hi].b) * a
            lut[i * 4] = UInt8((r * 255).rounded())
            lut[i * 4 + 1] = UInt8((g * 255).rounded())
            lut[i * 4 + 2] = UInt8((b * 255).rounded())
            lut[i * 4 + 3] = UInt8((a * 255).rounded())
        }
        return lut
    }
}
