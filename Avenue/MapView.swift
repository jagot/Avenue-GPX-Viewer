//
//  MapView.swift
//  Avenue
//
//  Created by Vincent on 8/7/19.
//  Copyright © 2019 Vincent. All rights reserved.
//

import Cocoa
import MapKit
import CoreGPX

class MapView: MKMapView {
    
    var document: Document? {
        return self.window?.windowController?.document as? Document
    }
    
    private var trackLength = 0.0
    private var trackDuration = 0.0
    
    /// Line overlays of every track segment and route. Kept even while the
    /// heatmap is shown instead of them, so they can be restored (and shown on the mini map).
    private(set) var trackOverlays: [MKPolyline] = []
    
    /// Built lazily the first time heatmap mode is needed.
    private var heatmapOverlay: HeatmapOverlay?
    private var isBuildingHeatmap = false
    
    func loadedGPXData(_ data: Data, _ windowCon: WindowController) {
        let indicator = NSProgressIndicator(frame: self.frame)
        let visualView = NSVisualEffectView(frame: self.frame)
        visualView.blendingMode = .withinWindow
        visualView.material = .popover

        indicator.style = .spinning
        indicator.startAnimation(self)
        
        DispatchQueue.global(qos: .userInitiated).async {
            
            // UI start parse indication
            DispatchQueue.main.sync {
                self.setUserInteraction(state: false)
                windowCon.contentViewController?.view.addSubview(visualView)
                windowCon.contentViewController?.view.addSubview(indicator)
                indicator.translatesAutoresizingMaskIntoConstraints = false
                visualView.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint(item: indicator, attribute: .centerX, relatedBy: .equal, toItem: self, attribute: .centerX, multiplier: 1, constant: 0).isActive = true
                NSLayoutConstraint(item: indicator, attribute: .centerY, relatedBy: .equal, toItem: self, attribute: .centerY, multiplier: 1, constant: 0).isActive = true
                NSLayoutConstraint(item: visualView, attribute: .width, relatedBy: .equal, toItem: self, attribute: .width, multiplier: 1, constant: 0).isActive = true
                NSLayoutConstraint(item: visualView, attribute: .height, relatedBy: .equal, toItem: self, attribute: .height, multiplier: 1, constant: 0).isActive = true
            }

            // Parsing. Async as it may take a long time, dependent on file.
            let fileGPX = GPXParser(withData: data).parsedData()
            
            // UI end parse release
            DispatchQueue.main.sync {
                
                self.setUserInteraction(state: true)
                indicator.removeFromSuperview()
                visualView.removeFromSuperview()
                indicator.stopAnimation(self)
                guard let fileGPX = fileGPX else { return }
                var length = 0.0
                var timeInterval = 0.0
                for track in fileGPX.tracks {
                    for trackseg in track.segments {
                        length += trackseg.length()
                    }
                    for trackseg in track.segments {
                        guard let startTime = trackseg.points.first?.time,
                              let endTime = trackseg.points.last?.time else { continue }
                        let timeBetween = endTime.timeIntervalSince(startTime)
                        timeInterval += timeBetween
                    }
                }
                
                for route in fileGPX.routes {
                    length += route.length()
                    guard let startTime = route.points.first?.time,
                          let endTime = route.points.last?.time else { continue }
                    let timeBetween = endTime.timeIntervalSince(startTime)
                    timeInterval += timeBetween
                }
                
                self.trackLength = length
                self.trackDuration = timeInterval
                
                self.updateBarInfo()

                self.document?.gpx = fileGPX
                self.loadedGPXFile()
                NotificationCenter.default.post(Notification(name: Notification.Name("GPXFileFinishedLoading")))
            }

        }
    }
    
    func updateBarInfo() {
        let timeText = self.trackDuration > 0 ? "\(ElapsedTime.getString(from: self.trackDuration))｜": ""
        if let windowController = window?.windowController as? WindowController {
            windowController.barDistance.stringValue = "\(timeText)\(self.trackLength.toDistance(type: Preferences.shared.distanceUnitType))"
        }
    }
    
    func loadedGPXFile() {
        guard let document = document, let root = document.gpx else { fatalError("this shouldn't happen...") }
        document.extent = .init()
        
        print("MapView: GPX Object Loaded \(root)")
        
        trackOverlays = []
        heatmapOverlay = nil
        
        for waypoint in root.waypoints {
            self.addAnnotation(waypoint)
        }
        
        for track in root.tracks {
            for segment in track.segments {
                let overlay = segment.overlay
                trackOverlays.append(overlay)
                
                for trkpt in segment.points {
                    document.extent.extendAreaToIncludeLocation(trkpt.coordinate)
                }
            }
        }
        
        for route in root.routes {
            let overlay = route.overlay
            trackOverlays.append(overlay)
            for point in route.points {
                document.extent.extendAreaToIncludeLocation(point.coordinate)
            }
        }
        
        for waypoint in root.waypoints {
            document.extent.extendAreaToIncludeLocation(waypoint.coordinate)
        }
        // reduce region span being too close to bounds of view
        document.extent.region = MapView.paddedRegion(document.extent.region, factor: 1.25)
        
        self.setRegion(document.extent.region, animated: true)
        
        updateTrackRendering()
    }
    
    /// Shows the tracks either as lines or as a heatmap, following `Preferences.heatmapEnabled`.
    /// Also re-creates the heatmap overlay so a new renderer picks up changed settings.
    func updateTrackRendering() {
        if let heatmap = heatmapOverlay {
            removeOverlay(heatmap)
        }
        
        guard Preferences.shared.heatmapEnabled else {
            showTrackLines()
            return
        }
        
        guard let heatmap = heatmapOverlay else {
            // Keep showing lines until the index is ready.
            showTrackLines()
            buildHeatmapOverlay()
            return
        }
        
        removeOverlays(trackOverlays)
        addOverlay(heatmap, level: .aboveLabels)
    }
    
    private func showTrackLines() {
        let shown = Set(overlays.compactMap { $0 as? MKPolyline }.map { ObjectIdentifier($0) })
        for overlay in trackOverlays where !shown.contains(ObjectIdentifier(overlay)) {
            addOverlay(overlay, level: .aboveLabels)
        }
    }
    
    private func buildHeatmapOverlay() {
        guard !isBuildingHeatmap, let gpx = document?.gpx else { return }
        isBuildingHeatmap = true
        DispatchQueue.global(qos: .userInitiated).async {
            let overlay = HeatmapOverlay(gpx: gpx)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.isBuildingHeatmap = false
                // The document may have been reloaded while building; only keep a result for the current one.
                guard self.document?.gpx === gpx else { self.updateTrackRendering(); return }
                self.heatmapOverlay = overlay
                self.updateTrackRendering()
            }
        }
    }
    
    /// Enlarges `region` by `factor` and clamps it to what `MKMapView.setRegion` accepts.
    /// MapKit raises an exception for spans beyond 180° x 360°, non-finite values or an
    /// out-of-range centre, which a track spanning (almost) the whole world would otherwise cause.
    static func paddedRegion(_ region: MKCoordinateRegion, factor: Double) -> MKCoordinateRegion {
        func clamp(_ value: Double, _ limit: Double) -> Double {
            guard value.isFinite else { return limit }
            return min(max(value, 0), limit)
        }
        func clampCenter(_ value: Double, _ limit: Double) -> Double {
            guard value.isFinite else { return 0 }
            return min(max(value, -limit), limit)
        }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: clampCenter(region.center.latitude, 90),
                                           longitude: clampCenter(region.center.longitude, 180)),
            span: MKCoordinateSpan(latitudeDelta: clamp(region.span.latitudeDelta * factor, 180),
                                   longitudeDelta: clamp(region.span.longitudeDelta * factor, 360)))
    }
    
    /// Sets all user interactable UI enabledness based on state parameter.
    func setUserInteraction(state: Bool) {
        self.isZoomEnabled = state
        self.isPitchEnabled = state
        self.isRotateEnabled = state
        self.isScrollEnabled = state
    }
    
}

