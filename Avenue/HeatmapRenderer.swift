//
//  HeatmapRenderer.swift
//  Avenue
//

import Cocoa
import MapKit

/// Draws a `HeatmapOverlay` as a colour-mapped density image, one tile at a time.
class HeatmapRenderer: MKOverlayRenderer {

    /// Percentile of non-empty coarse cells that maps to full density.
    static let referencePercentile = 0.95
    /// Largest tile edge in cells we are willing to allocate.
    private static let maxTileEdge = 4096

    let heatmapOverlay: HeatmapOverlay
    let settings: HeatmapSettings
    private let lut: [UInt8]

    private let lock = NSLock()
    private var referenceCache: [Int: Float] = [:]

    init(overlay: HeatmapOverlay, settings: HeatmapSettings) {
        self.heatmapOverlay = overlay
        self.settings = settings
        self.lut = settings.ramp.makeLUT()
        super.init(overlay: overlay)
    }

    /// Reference count for this zoom level, computed once per quarter-octave of zoom.
    func reference(for zoomScale: MKZoomScale) -> Float {
        let key = Int((log2(Double(zoomScale)) * 4).rounded())
        lock.lock()
        if let cached = referenceCache[key] { lock.unlock(); return cached }
        lock.unlock()
        let h = settings.blurHalfWidth
        let value = HeatmapDensity.referenceCount(overlay: heatmapOverlay, zoomScale: Double(zoomScale),
                                                  cellSize: Double(2 * h + 1), percentile: Self.referencePercentile)
        lock.lock(); referenceCache[key] = value; lock.unlock()
        return value
    }

    /// Premultiplied RGBA, row 0 at the north edge. One cell per screen point.
    func makeTilePixels(mapRect: MKMapRect, zoomScale: MKZoomScale) -> (width: Int, height: Int, pixels: [UInt8])? {
        let w = Int((mapRect.width * Double(zoomScale)).rounded(.up))
        let h = Int((mapRect.height * Double(zoomScale)).rounded(.up))
        guard w > 0, h > 0, w <= Self.maxTileEdge, h <= Self.maxTileEdge else { return nil }

        let half = settings.blurHalfWidth
        let pad = HeatmapDensity.padding(forHalfWidth: half)
        let bw = w + 2 * pad, bh = h + 2 * pad
        // Use the integer cell count so adjacent tiles agree on the grid.
        let cellsPerMapPoint = Double(w) / mapRect.width

        let counts = HeatmapDensity.splat(overlay: heatmapOverlay, mapRect: mapRect, cellsPerMapPoint: cellsPerMapPoint,
                                          pad: pad, width: bw, height: bh)
        guard counts.contains(where: { $0 > 0 }) else { return nil }
        let blurred = HeatmapDensity.boxBlur(counts, width: bw, height: bh, halfWidth: half)
        let side = Float(2 * half + 1)
        let pixels = HeatmapDensity.colorize(blurred: blurred, width: bw, height: bh, pad: pad,
                                             reference: reference(for: zoomScale), area: side * side,
                                             gain: Float(settings.gain), lut: lut)
        return (w, h, pixels)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let tile = makeTilePixels(mapRect: mapRect, zoomScale: zoomScale) else { return }
        let data = Data(tile.pixels)
        guard let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(width: tile.width, height: tile.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: tile.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return }

        // The context is y-down, a CGImage is drawn y-up: flip so row 0 lands at the north edge.
        let rect = self.rect(for: mapRect)
        context.saveGState()
        context.interpolationQuality = .high
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        context.restoreGState()
    }
}
