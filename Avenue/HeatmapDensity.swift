//
//  HeatmapDensity.swift
//  Avenue
//
//  The numeric core of heatmap rendering, kept free of drawing code so it can
//  be unit tested: splatting points into a grid, blurring, finding a global
//  reference density and mapping density to colour.
//

import Foundation
import MapKit

/// User-facing heatmap settings captured when a renderer is created.
struct HeatmapSettings: Equatable {
    var ramp: HeatmapColorRamp = .blueToRed
    /// Blur radius in screen points, 1...50.
    var radius: Double = 8
    /// 0...1, see `gain`.
    var intensity: Double = 0.5

    static var current: HeatmapSettings {
        let prefs = Preferences.shared
        return HeatmapSettings(ramp: HeatmapColorRamp(rawValue: prefs.heatmapRampIndex) ?? .blueToRed,
                               radius: prefs.heatmapRadius,
                               intensity: prefs.heatmapIntensity)
    }

    /// Multiplier on normalised density: 0.25 at intensity 0, 1 at 0.5, 4 at 1.
    var gain: Double { return pow(4, 2 * min(max(intensity, 0), 1) - 1) }

    /// Half-width in cells of each of the three box-blur passes.
    var blurHalfWidth: Int { return HeatmapDensity.halfWidth(forRadius: radius) }
}

enum HeatmapDensity {

    /// Half-width of each box pass. Three passes of half-width `h` approximate a
    /// Gaussian whose visible extent is roughly `2h + 1` cells.
    static func halfWidth(forRadius radius: Double) -> Int {
        return max(1, Int((radius / 2).rounded()))
    }

    /// Number of padding cells needed around a tile so that blurring is
    /// seamless across tile borders (3 passes, each spreading by `h`).
    static func padding(forHalfWidth h: Int) -> Int { return 3 * h }

    /// Counts points per cell. The buffer has `width` x `height` cells and covers
    /// `mapRect` enlarged by `pad` cells on every side. `cellsPerMapPoint` is the
    /// cell resolution.
    static func splat(overlay: HeatmapOverlay, mapRect: MKMapRect, cellsPerMapPoint cs: Double,
                      pad: Int, width: Int, height: Int) -> [Float] {
        var buffer = [Float](repeating: 0, count: width * height)
        let padMap = Double(pad) / cs
        let query = MKMapRect(x: mapRect.minX - padMap, y: mapRect.minY - padMap,
                              width: mapRect.width + 2 * padMap, height: mapRect.height + 2 * padMap)
        overlay.forEachPoint(in: query) { p in
            let ix = Int(((p.x - query.minX) * cs).rounded(.down))
            let iy = Int(((p.y - query.minY) * cs).rounded(.down))
            if ix >= 0 && ix < width && iy >= 0 && iy < height {
                buffer[iy * width + ix] += 1
            }
        }
        return buffer
    }

    /// Three-pass separable box blur with zero beyond the edges. Total mass inside
    /// the buffer is preserved as long as nothing reaches the edge.
    static func boxBlur(_ source: [Float], width: Int, height: Int, halfWidth h: Int) -> [Float] {
        var a = source
        var b = [Float](repeating: 0, count: source.count)
        for _ in 0..<3 {
            boxPass(a, &b, width: width, height: height, h: h, horizontal: true)
            boxPass(b, &a, width: width, height: height, h: h, horizontal: false)
        }
        return a
    }

    private static func boxPass(_ src: [Float], _ dst: inout [Float], width: Int, height: Int, h: Int, horizontal: Bool) {
        let lines = horizontal ? height : width
        let length = horizontal ? width : height
        let stride = horizontal ? 1 : width
        let lineStride = horizontal ? width : 1
        let norm = 1 / Double(2 * h + 1)
        for line in 0..<lines {
            let base = line * lineStride
            // Double accumulator: a Float running sum leaves residue that would
            // show up as faint haze over empty areas.
            var sum: Double = 0
            // Window for output index 0 is [-h, h].
            for i in 0..<min(h + 1, length) { sum += Double(src[base + i * stride]) }
            for i in 0..<length {
                dst[base + i * stride] = Float(sum * norm)
                let add = i + h + 1
                let remove = i - h
                if add < length { sum += Double(src[base + add * stride]) }
                if remove >= 0 { sum -= Double(src[base + remove * stride]) }
            }
        }
    }

    /// A reference point count used to normalise density consistently over every
    /// tile: the `percentile` (0...1) of the counts of non-empty square cells
    /// of `cellSize` screen points at `zoomScale`. Never less than 1.
    static func referenceCount(overlay: HeatmapOverlay, zoomScale: Double, cellSize: Double, percentile: Double) -> Float {
        var counts: [Int64: Int32] = [:]
        let k = zoomScale / cellSize
        overlay.forEachPoint { p in
            let ix = Int64((p.x * k).rounded(.down))
            let iy = Int64((p.y * k).rounded(.down))
            counts[(ix << 32) ^ (iy & 0xFFFF_FFFF), default: 0] += 1
        }
        guard !counts.isEmpty else { return 1 }
        let sorted = counts.values.sorted()
        let index = min(max(Int((Double(sorted.count - 1) * percentile).rounded()), 0), sorted.count - 1)
        return max(Float(sorted[index]), 1)
    }

    /// Maps blurred density to premultiplied RGBA bytes, cropping `pad` cells
    /// from each side. `area` is the blur window area in cells, which converts
    /// density per cell to an expected count per window so it is comparable with
    /// `reference`.
    static func colorize(blurred: [Float], width: Int, height: Int, pad: Int,
                         reference: Float, area: Float, gain: Float, lut: [UInt8]) -> [UInt8] {
        let outW = width - 2 * pad, outH = height - 2 * pad
        var out = [UInt8](repeating: 0, count: max(outW, 0) * max(outH, 0) * 4)
        guard outW > 0, outH > 0 else { return out }
        let scale = area * gain / reference
        let last = Float(HeatmapColorRamp.lutSize - 1)
        for y in 0..<outH {
            for x in 0..<outW {
                let d = blurred[(y + pad) * width + (x + pad)]
                guard d > 0 else { continue }
                let v = min((d * scale).squareRoot(), 1)
                let li = Int((v * last).rounded()) * 4
                let o = (y * outW + x) * 4
                out[o] = lut[li]; out[o + 1] = lut[li + 1]; out[o + 2] = lut[li + 2]; out[o + 3] = lut[li + 3]
            }
        }
        return out
    }
}
