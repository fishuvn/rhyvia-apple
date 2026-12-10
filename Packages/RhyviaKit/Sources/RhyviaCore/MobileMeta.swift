import Foundation

public struct MobileMetaResponse: Codable, Equatable, Sendable {
    public struct VersionThreshold: Codable, Equatable, Sendable {
        public let androidVersionCode: Int
        public let iosBuild: Int

        public init(androidVersionCode: Int, iosBuild: Int) {
            self.androidVersionCode = androidVersionCode
            self.iosBuild = iosBuild
        }
    }

    public struct MaintenanceNotice: Codable, Equatable, Sendable {
        public let active: Bool
        public let message: String?

        public init(active: Bool, message: String? = nil) {
            self.active = active
            self.message = message
        }
    }

    public struct MapStylesConfig: Codable, Equatable, Sendable {
        public let light: String
        public let dark: String

        public init(light: String, dark: String) {
            self.light = light
            self.dark = dark
        }
    }

    public struct FeatureFlags: Codable, Equatable, Sendable {
        public let notificationsEnabled: Bool
        public let mobileModerationEnabled: Bool
        public let videoReportsEnabled: Bool

        public init(
            notificationsEnabled: Bool = true,
            mobileModerationEnabled: Bool = true,
            videoReportsEnabled: Bool = false
        ) {
            self.notificationsEnabled = notificationsEnabled
            self.mobileModerationEnabled = mobileModerationEnabled
            self.videoReportsEnabled = videoReportsEnabled
        }
    }

    public let apiVersion: Int
    public let canonicalDomain: String
    public let configured: Bool
    public let minVersion: VersionThreshold
    public let recommendedVersion: VersionThreshold
    public let maintenance: MaintenanceNotice
    public let mapStyles: MapStylesConfig
    public let featureFlags: FeatureFlags
    public let updatedAt: String?

    public init(
        apiVersion: Int,
        canonicalDomain: String,
        configured: Bool,
        minVersion: VersionThreshold,
        recommendedVersion: VersionThreshold,
        maintenance: MaintenanceNotice,
        mapStyles: MapStylesConfig,
        featureFlags: FeatureFlags,
        updatedAt: String? = nil
    ) {
        self.apiVersion = apiVersion
        self.canonicalDomain = canonicalDomain
        self.configured = configured
        self.minVersion = minVersion
        self.recommendedVersion = recommendedVersion
        self.maintenance = maintenance
        self.mapStyles = mapStyles
        self.featureFlags = featureFlags
        self.updatedAt = updatedAt
    }

    /// Web `/api/v1/meta` returns HTTP 200 with default values and `updatedAt == nil` when its
    /// configuration lookup fails, even when `configured` is `true`. Only responses backed by a
    /// persisted configuration timestamp are authoritative for clearing or relaxing launch gates.
    public var isAuthoritative: Bool {
        guard configured, let updatedAt else { return false }
        return !updatedAt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public enum VersionGateDecision: Equatable, Sendable {
    case upToDate
    case softUpdateRecommended(recommendedBuild: Int)
    case hardUpdateRequired(minBuild: Int)
    case maintenanceBlocked(message: String)
}

public enum VersionGateEvaluator {
    public static func evaluate(currentBuild: Int, meta: MobileMetaResponse) -> VersionGateDecision {
        if meta.maintenance.active {
            let trimmed = meta.maintenance.message?.trimmingCharacters(in: .whitespacesAndNewlines)
            return .maintenanceBlocked(
                message: (trimmed?.isEmpty == false ? trimmed : nil)
                    ?? "RHYVIA is undergoing brief maintenance. Please try again shortly."
            )
        }
        if currentBuild < meta.minVersion.iosBuild {
            return .hardUpdateRequired(minBuild: meta.minVersion.iosBuild)
        }
        if currentBuild < meta.recommendedVersion.iosBuild {
            return .softUpdateRecommended(recommendedBuild: meta.recommendedVersion.iosBuild)
        }
        return .upToDate
    }
}

public enum RhyviaAppVersion {
    public static let fallbackMarketingVersion = "0.1.0"
    public static let fallbackBuildNumber = 1

    public static func resolve(from bundle: Bundle = .main) -> String {
        resolve(infoDictionaryValue: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
    }

    public static func resolve(infoDictionaryValue: String?) -> String {
        guard let raw = infoDictionaryValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              !raw.hasPrefix("$(") else {
            return fallbackMarketingVersion
        }
        return raw
    }

    public static func resolveBuild(from bundle: Bundle = .main) -> Int {
        resolveBuild(infoDictionaryValue: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
    }

    public static func resolveBuild(infoDictionaryValue: String?) -> Int {
        guard let raw = infoDictionaryValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              let parsed = Int(raw),
              parsed > 0 else {
            return fallbackBuildNumber
        }
        return parsed
    }
}

public enum CanonicalErrorCode: String, Codable, Equatable, Sendable {
    case unauthenticated = "UNAUTHENTICATED"
    case suspended = "SUSPENDED"
    case forbidden = "FORBIDDEN"
    case validationError = "VALIDATION_ERROR"
    case notFound = "NOT_FOUND"
    case conflict = "CONFLICT"
    case rateLimited = "RATE_LIMITED"
    case uploadExpired = "UPLOAD_EXPIRED"
    case unavailable = "UNAVAILABLE"
    case internalError = "INTERNAL_ERROR"
}

public struct AppError: Error, Equatable, Sendable {
    public let code: CanonicalErrorCode
    public let message: String
    public let retryable: Bool
    public let retryAfterSeconds: Int?

    public init(
        code: CanonicalErrorCode,
        message: String,
        retryable: Bool = false,
        retryAfterSeconds: Int? = nil
    ) {
        self.code = code
        self.message = message
        self.retryable = retryable
        self.retryAfterSeconds = retryAfterSeconds
    }
}
