import CoreLocation
import MapLibre
import SwiftUI
import UIKit
import RhyviaAppShell
import RhyviaCore

/// Native MapLibre GL Native (`MLNMapView`) bridge for cabinet-aware venue discovery on iOS & iPadOS.
/// - Zero MapLibre internal clustering (`options: nil`): `CabinetClusterEngine` owns 100% of clustering.
/// - GPU-rendered `MLNShapeSource` + `MLNCircleStyleLayer` + `MLNSymbolStyleLayer`.
/// - Preserves OpenFreeMap / MapLibre attribution and logo controls.
struct RhyviaMapLibreView: UIViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme
    // Match Android's initial browsing area. Only Locate Me requests a device position.
    static let initialCenter = CLLocationCoordinate2D(latitude: 21.0285, longitude: 105.8542)
    let props: VenueMapCanvasProps

    private var activeStyleURL: URL? {
        let raw = colorScheme == .dark ? props.mapStyles.dark : props.mapStyles.light
        return URL(string: raw)
    }

    func makeCoordinator() -> RhyviaMapLibreCoordinator {
        RhyviaMapLibreCoordinator(props: props)
    }

    func makeUIView(context: Context) -> MLNMapView {
        let mapView = MLNMapView(frame: .zero, styleURL: activeStyleURL)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.delegate = context.coordinator
        mapView.attributionButton.isHidden = false
        mapView.logoView.isHidden = false
        mapView.showsUserLocation = false
        mapView.setCenter(
            Self.initialCenter,
            zoomLevel: VenueDiscoveryStore.defaultZoom,
            animated: false
        )

        let tapGesture = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(RhyviaMapLibreCoordinator.handleMapTap(_:))
        )
        for existing in mapView.gestureRecognizers ?? [] where existing is UITapGestureRecognizer {
            tapGesture.require(toFail: existing)
        }
        mapView.addGestureRecognizer(tapGesture)

        context.coordinator.mapView = mapView
        context.coordinator.appliedStyleURL = activeStyleURL
        return mapView
    }

    func updateUIView(_ mapView: MLNMapView, context: Context) {
        context.coordinator.props = props
        if let desiredURL = activeStyleURL, context.coordinator.appliedStyleURL != desiredURL {
            context.coordinator.appliedStyleURL = desiredURL
            mapView.styleURL = desiredURL
        }
        context.coordinator.syncLayersIfReady(on: mapView)
        context.coordinator.applyCameraCommandIfNeeded(on: mapView)
    }
}

@MainActor
final class RhyviaMapLibreCoordinator: NSObject, MLNMapViewDelegate {
    private static let markersSourceID = "rhyvia-venue-markers"
    private static let userSourceID = "rhyvia-user-location"
    private static let userLayerID = "rhyvia-user-location-circle"
    private static let markerCircleLayerIDs: Set<String> = [
        "rhyvia-circle-venue-confirmed",
        "rhyvia-circle-venue-zero",
        "rhyvia-circle-venue-unknown",
        "rhyvia-circle-venue-selected",
        "rhyvia-circle-cluster-default",
        "rhyvia-circle-cluster-selected",
    ]
    private static let markerLabelLayerIDs: Set<String> = [
        "rhyvia-label-light",
        "rhyvia-label-dark",
    ]

    var props: VenueMapCanvasProps
    weak var mapView: MLNMapView?
    var appliedStyleURL: URL?
    private var lastAppliedCameraNonce = 0
    private var didEmitInitialViewport = false

    init(props: VenueMapCanvasProps) {
        self.props = props
        super.init()
    }

    nonisolated func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        _ = style
        MainActor.assumeIsolated {
            self.syncLayersIfReady(on: mapView)
            if !self.didEmitInitialViewport {
                self.didEmitInitialViewport = true
                self.emitViewport(from: mapView, userInitiated: false)
            }
        }
    }

    nonisolated func mapView(
        _ mapView: MLNMapView,
        regionDidChangeWith reason: MLNCameraChangeReason,
        animated: Bool
    ) {
        MainActor.assumeIsolated {
            let userInitiated = reason.contains(.gesturePan)
                || reason.contains(.gesturePinch)
                || reason.contains(.gestureZoomIn)
                || reason.contains(.gestureZoomOut)
                || reason.contains(.gestureOneFingerZoom)
            self.emitViewport(from: mapView, userInitiated: userInitiated)
        }
    }

    @objc
    func handleMapTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, let mapView else { return }
        let point = gesture.location(in: mapView)
        let hitRect = CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)
        let queryLayers = Self.markerCircleLayerIDs.union(Self.markerLabelLayerIDs)
        let features = mapView.visibleFeatures(in: hitRect, styleLayerIdentifiers: queryLayers)
        if let hitID = features.compactMap({ $0.attribute(forKey: "markerId") as? String }).first,
           let matched = props.markers.first(where: { $0.id == hitID }) {
            props.onSelectMarker(matched)
        } else {
            props.onSelectMarker(nil)
        }
    }

    func syncLayersIfReady(on mapView: MLNMapView) {
        guard let style = mapView.style else { return }
        if style.source(withIdentifier: Self.markersSourceID) == nil {
            installSourcesAndLayers(on: style)
        }
        if let markerSource = style.source(withIdentifier: Self.markersSourceID) as? MLNShapeSource {
            let features = props.markers.map {
                RhyviaMapLibreFeatureBuilder.buildFeature(for: $0, selectedID: props.selectedMarkerID)
            }
            markerSource.shape = MLNShapeCollectionFeature(shapes: features)
        }
        if let userSource = style.source(withIdentifier: Self.userSourceID) as? MLNShapeSource {
            if let fix = props.userLocation {
                let point = MLNPointFeature()
                point.coordinate = CLLocationCoordinate2D(latitude: fix.lat, longitude: fix.lng)
                userSource.shape = MLNShapeCollectionFeature(shapes: [point])
            } else {
                userSource.shape = MLNShapeCollectionFeature(shapes: [])
            }
        }
    }

    func applyCameraCommandIfNeeded(on mapView: MLNMapView) {
        guard let command = props.cameraCommand, command.nonce != lastAppliedCameraNonce else {
            return
        }
        lastAppliedCameraNonce = command.nonce
        if let bounds = command.bounds, bounds.minLng <= bounds.maxLng, bounds.minLat < bounds.maxLat {
            let coordBounds = MLNCoordinateBounds(
                sw: CLLocationCoordinate2D(latitude: bounds.minLat, longitude: bounds.minLng),
                ne: CLLocationCoordinate2D(latitude: bounds.maxLat, longitude: bounds.maxLng)
            )
            let padding = UIEdgeInsets(top: 96, left: 48, bottom: 220, right: 48)
            mapView.setVisibleCoordinateBounds(
                coordBounds,
                edgePadding: padding,
                animated: true,
                completionHandler: nil
            )
        } else {
            mapView.setCenter(
                CLLocationCoordinate2D(latitude: command.lat, longitude: command.lng),
                zoomLevel: command.zoom,
                animated: true
            )
        }
    }

    private func emitViewport(from mapView: MLNMapView, userInitiated: Bool) {
        let visible = mapView.visibleCoordinateBounds
        let bounds = ViewportBounds(
            minLat: visible.sw.latitude,
            minLng: visible.sw.longitude,
            maxLat: visible.ne.latitude,
            maxLng: visible.ne.longitude
        )
        guard bounds.isValid else { return }
        props.onViewportChanged(
            MapViewportSnapshot(bounds: bounds, zoom: mapView.zoomLevel, userInitiated: userInitiated)
        )
    }

    private func installSourcesAndLayers(on style: MLNStyle) {
        let markerSource = MLNShapeSource(identifier: Self.markersSourceID, features: [], options: nil)
        style.addSource(markerSource)

        let userSource = MLNShapeSource(identifier: Self.userSourceID, features: [], options: nil)
        style.addSource(userSource)

        addUserLocationLayer(on: style, source: userSource)
        addMarkerCircleLayers(on: style, source: markerSource)
        addMarkerLabelLayers(on: style, source: markerSource)
    }

    private func addUserLocationLayer(on style: MLNStyle, source: MLNShapeSource) {
        let layer = MLNCircleStyleLayer(identifier: Self.userLayerID, source: source)
        layer.circleRadius = NSExpression(forConstantValue: 7.0)
        layer.circleColor = NSExpression(forConstantValue: UIColor(red: 0.129, green: 0.322, blue: 0.639, alpha: 1))
        layer.circleStrokeColor = NSExpression(forConstantValue: UIColor.white)
        layer.circleStrokeWidth = NSExpression(forConstantValue: 2.5)
        style.addLayer(layer)
    }

    private func addMarkerCircleLayers(on style: MLNStyle, source: MLNShapeSource) {
        let terracotta = UIColor(red: 0.784, green: 0.294, blue: 0.192, alpha: 1)
        let cobalt = UIColor(red: 0.129, green: 0.322, blue: 0.639, alpha: 1)
        let ink = UIColor(red: 0.11, green: 0.12, blue: 0.15, alpha: 1)
        let zeroBg = UIColor(red: 0.94, green: 0.93, blue: 0.90, alpha: 1)
        let unknownBg = UIColor(red: 0.98, green: 0.92, blue: 0.80, alpha: 1)
        let amber = UIColor(red: 0.706, green: 0.325, blue: 0.035, alpha: 1)

        let specs: [MapCircleSpec] = [
            MapCircleSpec(id: "rhyvia-circle-venue-unknown", key: "venue_unknown", fill: unknownBg, stroke: amber),
            MapCircleSpec(id: "rhyvia-circle-venue-zero", key: "venue_zero", fill: zeroBg, stroke: ink),
            MapCircleSpec(
                id: "rhyvia-circle-venue-confirmed",
                key: "venue_confirmed",
                fill: terracotta,
                stroke: .white
            ),
            MapCircleSpec(id: "rhyvia-circle-cluster-default", key: "cluster_default", fill: ink, stroke: .white),
            MapCircleSpec(id: "rhyvia-circle-venue-selected", key: "venue_selected", fill: cobalt, stroke: .white),
            MapCircleSpec(id: "rhyvia-circle-cluster-selected", key: "cluster_selected", fill: cobalt, stroke: .white),
        ]

        for spec in specs {
            let layer = MLNCircleStyleLayer(identifier: spec.id, source: source)
            layer.predicate = NSPredicate(format: "styleKey == %@", spec.key)
            layer.circleRadius = NSExpression(forKeyPath: "radius")
            layer.circleColor = NSExpression(forConstantValue: spec.fill)
            layer.circleStrokeColor = NSExpression(forConstantValue: spec.stroke)
            layer.circleStrokeWidth = NSExpression(forKeyPath: "strokeWidth")
            style.addLayer(layer)
        }
    }

    private func addMarkerLabelLayers(on style: MLNStyle, source: MLNShapeSource) {
        let lightLabel = MLNSymbolStyleLayer(identifier: "rhyvia-label-light", source: source)
        lightLabel.predicate = NSPredicate(format: "labelTone == %@", "light")
        lightLabel.text = NSExpression(forKeyPath: "badgeLabel")
        lightLabel.textFontNames = NSExpression(forConstantValue: ["Noto Sans Regular"])
        lightLabel.textColor = NSExpression(forConstantValue: UIColor.white)
        lightLabel.textFontSize = NSExpression(forKeyPath: "textSize")
        lightLabel.textAllowsOverlap = NSExpression(forConstantValue: true)
        lightLabel.textIgnoresPlacement = NSExpression(forConstantValue: true)
        style.addLayer(lightLabel)

        let darkLabel = MLNSymbolStyleLayer(identifier: "rhyvia-label-dark", source: source)
        darkLabel.predicate = NSPredicate(format: "labelTone == %@", "dark")
        darkLabel.text = NSExpression(forKeyPath: "badgeLabel")
        darkLabel.textFontNames = NSExpression(forConstantValue: ["Noto Sans Regular"])
        darkLabel.textColor = NSExpression(forConstantValue: UIColor(red: 0.11, green: 0.12, blue: 0.15, alpha: 1))
        darkLabel.textFontSize = NSExpression(forKeyPath: "textSize")
        darkLabel.textAllowsOverlap = NSExpression(forConstantValue: true)
        darkLabel.textIgnoresPlacement = NSExpression(forConstantValue: true)
        style.addLayer(darkLabel)
    }
}

private struct MapCircleSpec {
    let id: String
    let key: String
    let fill: UIColor
    let stroke: UIColor
}

private enum RhyviaMapLibreFeatureBuilder {
    static func buildFeature(for marker: ClusterMarker, selectedID: String?) -> MLNPointFeature {
        let feature = MLNPointFeature()
        feature.coordinate = CLLocationCoordinate2D(latitude: marker.lat, longitude: marker.lng)
        let isSelected = marker.id == selectedID
        switch marker {
        case .venue(let venue):
            feature.attributes = venueAttributes(venue, isSelected: isSelected)
        case .cluster(let cluster):
            feature.attributes = clusterAttributes(cluster, isSelected: isSelected)
        }
        return feature
    }

    private static func venueAttributes(_ venue: VenueClusterMarker, isSelected: Bool) -> [String: Any] {
        let styleKey: String
        let labelTone: String
        if isSelected {
            styleKey = "venue_selected"
            labelTone = "light"
        } else if venue.inventoryStatus == .unknown {
            styleKey = "venue_unknown"
            labelTone = "dark"
        } else if venue.inventoryStatus == .zeroConfirmed {
            styleKey = "venue_zero"
            labelTone = "dark"
        } else {
            styleKey = "venue_confirmed"
            labelTone = "light"
        }
        return [
            "markerId": venue.id,
            "badgeLabel": venue.badgeLabel,
            "styleKey": styleKey,
            "labelTone": labelTone,
            "radius": isSelected ? 20.0 : 16.0,
            "strokeWidth": isSelected ? 3.0 : 2.0,
            "textSize": 12.0,
        ]
    }

    private static func clusterAttributes(_ cluster: GroupClusterMarker, isSelected: Bool) -> [String: Any] {
        let baseRadius: Double = cluster.totalCabinets >= 100
            ? 26.0
            : (cluster.totalCabinets >= 25 ? 23.0 : 20.0)
        return [
            "markerId": cluster.id,
            "badgeLabel": cluster.badgeLabel,
            "styleKey": isSelected ? "cluster_selected" : "cluster_default",
            "labelTone": "light",
            "radius": isSelected ? baseRadius + 3.0 : baseRadius,
            "strokeWidth": isSelected ? 3.5 : 2.5,
            "textSize": 13.0,
        ]
    }
}
