import CoreLocation
import Foundation

public struct UserLocationFix: Equatable, Sendable {
    public let lat: Double
    public let lng: Double
    public let accuracyMeters: Int?

    public init(lat: Double, lng: Double, accuracyMeters: Int? = nil) {
        self.lat = lat
        self.lng = lng
        self.accuracyMeters = accuracyMeters
    }
}

public enum LocationFixResult: Equatable, Sendable {
    case success(UserLocationFix)
    case permissionDenied
    case providerDisabled
    case unavailable(String)
}

@MainActor
public protocol OneShotLocationProviding: AnyObject {
    func requestCurrentLocation() async -> LocationFixResult
}

/// Foreground-only one-shot location provider built on CoreLocation.
/// Never requests Always/background authorization and never registers continuous updates.
@MainActor
public final class CoreLocationOneShotProvider: NSObject, OneShotLocationProviding {
    private let manager: CLLocationManager
    private var pendingContinuation: CheckedContinuation<LocationFixResult, Never>?
    private var waitingForAuthorization = false

    public override init() {
        self.manager = CLLocationManager()
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.delegate = self
    }

    public func requestCurrentLocation() async -> LocationFixResult {
        if let existing = pendingContinuation {
            pendingContinuation = nil
            existing.resume(returning: .unavailable("Superseded by a newer location request."))
        }

        let status = manager.authorizationStatus
        switch status {
        case .denied, .restricted:
            return .permissionDenied
        case .notDetermined:
            waitingForAuthorization = true
            return await withCheckedContinuation { continuation in
                pendingContinuation = continuation
                manager.requestWhenInUseAuthorization()
            }
        case .authorizedWhenInUse, .authorizedAlways:
            waitingForAuthorization = false
            return await withCheckedContinuation { continuation in
                pendingContinuation = continuation
                manager.requestLocation()
            }
        @unknown default:
            return .unavailable("Unsupported location authorization status.")
        }
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        guard waitingForAuthorization else { return }
        switch status {
        case .notDetermined:
            return
        case .authorizedWhenInUse, .authorizedAlways:
            waitingForAuthorization = false
            manager.requestLocation()
        case .denied, .restricted:
            waitingForAuthorization = false
            finishPending(.permissionDenied)
        @unknown default:
            waitingForAuthorization = false
            finishPending(.unavailable("Location permission could not be confirmed."))
        }
    }

    private func handleLocationUpdate(_ location: CLLocation?) {
        waitingForAuthorization = false
        guard let location,
              location.coordinate.latitude.isFinite,
              location.coordinate.longitude.isFinite else {
            finishPending(.unavailable("Current position could not be determined. Pan the map manually."))
            return
        }
        let accuracy: Int? = (location.horizontalAccuracy >= 0 && location.horizontalAccuracy.isFinite)
            ? Int(location.horizontalAccuracy.rounded())
            : nil
        finishPending(
            .success(
                UserLocationFix(
                    lat: location.coordinate.latitude,
                    lng: location.coordinate.longitude,
                    accuracyMeters: accuracy
                )
            )
        )
    }

    private func handleLocationFailure(_ error: any Error) {
        waitingForAuthorization = false
        if let clError = error as? CLError, clError.code == .denied {
            finishPending(.permissionDenied)
        } else {
            finishPending(.unavailable("Unable to determine current location. Pan the map manually."))
        }
    }

    private func finishPending(_ result: LocationFixResult) {
        guard let continuation = pendingContinuation else { return }
        pendingContinuation = nil
        continuation.resume(returning: result)
    }
}

extension CoreLocationOneShotProvider: CLLocationManagerDelegate {
    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.handleAuthorizationChange(status)
        }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let latest = locations.last
        Task { @MainActor [weak self] in
            self?.handleLocationUpdate(latest)
        }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Task { @MainActor [weak self] in
            self?.handleLocationFailure(error)
        }
    }
}
