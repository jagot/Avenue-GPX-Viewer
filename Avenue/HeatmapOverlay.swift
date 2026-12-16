//
//  HeatmapOverlay.swift
//  Avenue
//
//  An overlay holding every track and route point of a GPX file, with a
//  uniform-grid spatial index so a renderer can cheaply fetch the points
//  inside a map rect.
//

import Foundation
import MapKit
import CoreGPX

/// Immutable once created, so it is safe to build on a background queue and
/// then query from the main thread or from MapKit's render threads.
class HeatmapOverlay: NSObject, MKOverlay {

    /// Upper bound for grid cells along each axis.
    private static let maxCellsPerAxis = 1024

    /// Number of points in the overlay.
    let pointCount: Int

    /// Bounds of the points, or `.null` when there are none.
    let pointBounds: MKMapRect

    // Grid index in CSR layout: the points of cell `c` are
    // `sortedPoints[cellStart[c]..<cellStart[c + 1]]`.
    private let columns: Int
    private let rows: Int
    private let cellWidth: Double
    private let cellHeight: Double
    private let cellStart: [Int32]
    private let sortedPoints: [MKMapPoint]

    /// The renderer paints splats whose radius is in screen points, so points
    /// near the edge bleed outside `pointBounds` by an amount that depends on
    /// the zoom level. The overlay therefore claims the whole world and relies
    /// on the index to reject empty tiles quickly.
    var boundingMapRect: MKMapRect { return .world }

    var coordinate: CLLocationCoordinate2D {
        return pointBounds.isNull ? CLLocationCoordinate2D() : MKMapPoint(x: pointBounds.midX, y: pointBounds.midY).coordinate
    }

    init(points: [MKMapPoint]) {
        pointCount = points.count

        guard let first = points.first else {
            pointBounds = .null
            columns = 0; rows = 0; cellWidth = 1; cellHeight = 1
            cellStart = [0]
            sortedPoints = []
            super.init()
            return
        }

        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        pointBounds = MKMapRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)

        // About 8 points per cell on average, within [1, maxCellsPerAxis].
        let perAxis = min(max(Int((Double(points.count) / 8).squareRoot()), 1), Self.maxCellsPerAxis)
        columns = perAxis
        rows = perAxis
        // Degenerate extents (a single point, or a perfectly straight N-S/E-W line)
        // still get a non-zero cell size.
        let cw = max(maxX - minX, 1) / Double(perAxis)
        let ch = max(maxY - minY, 1) / Double(perAxis)
        cellWidth = cw
        cellHeight = ch

        func cellIndex(_ p: MKMapPoint) -> Int {
            let cx = min(max(Int((p.x - minX) / cw), 0), perAxis - 1)
            let cy = min(max(Int((p.y - minY) / ch), 0), perAxis - 1)
            return cy * perAxis + cx
        }

        // Counting sort into cells.
        var starts = [Int32](repeating: 0, count: perAxis * perAxis + 1)
        for p in points { starts[cellIndex(p) + 1] += 1 }
        for c in 0..<(perAxis * perAxis) { starts[c + 1] += starts[c] }
        var fill = starts
        var sorted = [MKMapPoint](repeating: first, count: points.count)
        for p in points {
            let c = cellIndex(p)
            sorted[Int(fill[c])] = p
            fill[c] += 1
        }
        cellStart = starts
        sortedPoints = sorted
        super.init()
    }

    /// How fixes of one segment are joined so sparse logging draws a continuous trail.
    struct Interpolation: Equatable {
        /// Pairs of consecutive fixes further apart than this are not joined
        /// (flights, tunnels, a phone that was off), in meters.
        var maxGapMeters: Double = 200
        /// Spacing of the points inserted between two fixes, in meters.
        var spacingMeters: Double = 3
        /// Upper bound for the total number of points; the spacing grows to respect it.
        var maxPoints: Int = 4_000_000

        static let standard = Interpolation()
    }

    /// Returns all `segments` flattened, with extra points inserted between consecutive
    /// fixes of the same segment. Original points are always kept, in order.
    /// Gaps up to `spacingMeters` and beyond `maxGapMeters` are left alone, and
    /// separate segments are never joined.
    static func interpolated(_ segments: [[MKMapPoint]], _ options: Interpolation) -> [MKMapPoint] {
        let original = segments.reduce(0) { $0 + $1.count }
        guard options.spacingMeters > 0 else { return segments.flatMap { $0 } }

        // Estimate how many points we would add, and widen the spacing if over budget.
        var spacing = options.spacingMeters
        var length = 0.0
        for seg in segments where seg.count > 1 {
            for i in 1..<seg.count {
                let d = seg[i - 1].distance(to: seg[i])
                if d > spacing && d <= options.maxGapMeters { length += d }
            }
        }
        let budget = max(options.maxPoints - original, 0)
        if length / spacing > Double(budget) {
            spacing = budget > 0 ? length / Double(budget) : .infinity
        }

        var out: [MKMapPoint] = []
        out.reserveCapacity(original + Int(min(length / spacing, Double(budget))))
        for seg in segments {
            guard var previous = seg.first else { continue }
            out.append(previous)
            for p in seg.dropFirst() {
                let d = previous.distance(to: p)
                if d > spacing && d <= options.maxGapMeters {
                    let interior = Int((d / spacing).rounded(.up)) - 1
                    for k in 1...interior {
                        let t = Double(k) / Double(interior + 1)
                        out.append(MKMapPoint(x: previous.x + (p.x - previous.x) * t,
                                              y: previous.y + (p.y - previous.y) * t))
                    }
                }
                out.append(p)
                previous = p
            }
        }
        return out
    }

    /// Collects the track points of each segment and the points of each route, joining
    /// consecutive fixes as described by `interpolation` (`nil` keeps only the raw fixes).
    /// Points without both coordinates are skipped. Waypoints are not included.
    convenience init(gpx: GPXRoot, interpolation: Interpolation? = .standard) {
        func points(_ source: [(Double?, Double?)]) -> [MKMapPoint] {
            var result: [MKMapPoint] = []
            result.reserveCapacity(source.count)
            for (lat, lon) in source {
                guard let lat = lat, let lon = lon else { continue }
                let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                if CLLocationCoordinate2DIsValid(c) { result.append(MKMapPoint(c)) }
            }
            return result
        }
        var segments: [[MKMapPoint]] = []
        for track in gpx.tracks {
            for segment in track.segments {
                segments.append(points(segment.points.map { ($0.latitude, $0.longitude) }))
            }
        }
        for route in gpx.routes {
            segments.append(points(route.points.map { ($0.latitude, $0.longitude) }))
        }
        if let interpolation = interpolation {
            self.init(points: Self.interpolated(segments, interpolation))
        } else {
            self.init(points: segments.flatMap { $0 })
        }
    }

    /// Calls `body` once for every point in the overlay, in index order.
    func forEachPoint(_ body: (MKMapPoint) -> Void) {
        for p in sortedPoints { body(p) }
    }

    /// Calls `body` once for every point inside `rect` (min edges inclusive,
    /// max edges exclusive).
    func forEachPoint(in rect: MKMapRect, _ body: (MKMapPoint) -> Void) {
        guard pointCount > 0, rect.intersects(pointBounds) || rect.contains(MKMapPoint(x: pointBounds.minX, y: pointBounds.minY)) else { return }

        let minCol = min(max(Int((rect.minX - pointBounds.minX) / cellWidth), 0), columns - 1)
        let maxCol = min(max(Int((rect.maxX - pointBounds.minX) / cellWidth), 0), columns - 1)
        let minRow = min(max(Int((rect.minY - pointBounds.minY) / cellHeight), 0), rows - 1)
        let maxRow = min(max(Int((rect.maxY - pointBounds.minY) / cellHeight), 0), rows - 1)

        for row in minRow...maxRow {
            for col in minCol...maxCol {
                let c = row * columns + col
                for i in Int(cellStart[c])..<Int(cellStart[c + 1]) {
                    let p = sortedPoints[i]
                    if p.x >= rect.minX && p.x < rect.maxX && p.y >= rect.minY && p.y < rect.maxY {
                        body(p)
                    }
                }
            }
        }
    }
}
