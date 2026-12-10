import Foundation
import Observation
import RhyviaCore
import SwiftUI

/// Evaluates launch-time maintenance and minimum-version gates from `/api/v1/meta`,
/// exposes the exact same successful response's `MapStylesConfig` for map hydration,
/// keeps initial offline/5xx launches recoverable, and preserves server-confirmed
/// blocking gates across failed retries.
@MainActor
@Observable
public final class LaunchGateStore {
    public private(set) var decision: VersionGateDecision = .upToDate
    public private(set) var mapStyles: MobileMetaResponse.MapStylesConfig?
    public private(set) var isChecking = false
    public private(set) var versionCheckUnavailable = false
    public private(set) var retryErrorMessage: String?
    public private(set) var softUpdateDismissed = false

    private let currentBuild: Int
    private let fetchMeta: @Sendable () async -> Result<MobileMetaResponse, AppError>

    public var isBlocking: Bool {
        switch decision {
        case .maintenanceBlocked, .hardUpdateRequired:
            return true
        case .upToDate, .softUpdateRecommended:
            return false
        }
    }

    public init(
        currentBuild: Int,
        fetchMeta: @escaping @Sendable () async -> Result<MobileMetaResponse, AppError>
    ) {
        self.currentBuild = currentBuild
        self.fetchMeta = fetchMeta
    }

    public func refresh() async {
        guard !isChecking else { return }
        isChecking = true
        let result = await fetchMeta()
        switch result {
        case .success(let meta):
            applySuccess(meta)
        case .failure(let error):
            applyFailure(error.message)
        }
    }

    public func dismissSoftUpdate() {
        softUpdateDismissed = true
    }

    private func applySuccess(_ meta: MobileMetaResponse) {
        guard meta.isAuthoritative else {
            applyFailure("Version check unavailable.")
            return
        }
        let evaluated = VersionGateEvaluator.evaluate(currentBuild: currentBuild, meta: meta)
        let decisionChanged = evaluated != decision
        decision = evaluated
        mapStyles = meta.mapStyles
        isChecking = false
        versionCheckUnavailable = false
        retryErrorMessage = nil
        if decisionChanged {
            softUpdateDismissed = false
        }
    }

    private func applyFailure(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedMessage = trimmed.isEmpty ? "Version check unavailable." : trimmed
        isChecking = false
        retryErrorMessage = resolvedMessage
        if isBlocking {
            versionCheckUnavailable = false
        } else {
            versionCheckUnavailable = true
        }
    }
}

struct LaunchGateBlockingOverlayView: View {
    let store: LaunchGateStore

    var body: some View {
        VStack(spacing: 16) {
            Text(titleText)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(bodyText)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let retryError = store.retryErrorMessage, !retryError.isEmpty {
                Text(retryError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
            Button(store.isChecking ? "Checking…" : "Retry") {
                Task { await store.refresh() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.isChecking)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.primary.colorInvert())
    }

    private var titleText: String {
        switch store.decision {
        case .maintenanceBlocked: "Maintenance in progress"
        case .hardUpdateRequired: "Update required"
        case .upToDate, .softUpdateRecommended: ""
        }
    }

    private var bodyText: String {
        switch store.decision {
        case .maintenanceBlocked(let message):
            return message
        case .hardUpdateRequired(let minBuild):
            return "Update RHYVIA to build \(minBuild) or newer to continue."
        case .upToDate, .softUpdateRecommended:
            return ""
        }
    }
}

struct LaunchGateBannerView: View {
    let store: LaunchGateStore

    var body: some View {
        if store.versionCheckUnavailable {
            bannerRow(
                text: "Version check unavailable",
                actionLabel: store.isChecking ? "Checking…" : "Retry",
                disabled: store.isChecking
            ) {
                Task { await store.refresh() }
            }
        } else if case .softUpdateRecommended = store.decision, !store.softUpdateDismissed {
            bannerRow(
                text: "A newer RHYVIA version is available.",
                actionLabel: "Dismiss",
                disabled: false
            ) {
                store.dismissSoftUpdate()
            }
        }
    }

    private func bannerRow(
        text: String,
        actionLabel: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Text(text)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(actionLabel, action: action)
                .font(.footnote.weight(.semibold))
                .disabled(disabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.secondary.opacity(0.14))
    }
}
