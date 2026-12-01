import Foundation
import SwiftData

/// Bounded read-through offline cache models (ADR-0004).
/// Isolated inside `@ModelActor` for strict Swift 6 concurrency safety.
@Model
public final class CachedGame {
    @Attribute(.unique) public var id: String
    public var slug: String
    public var name: String
    public var shortName: String
    public var publisher: String
    public var sortOrder: Int
    public var cachedAt: Date

    public init(
        id: String,
        slug: String,
        name: String,
        shortName: String,
        publisher: String,
        sortOrder: Int,
        cachedAt: Date = Date()
    ) {
        self.id = id
        self.slug = slug
        self.name = name
        self.shortName = shortName
        self.publisher = publisher
        self.sortOrder = sortOrder
        self.cachedAt = cachedAt
    }
}

@Model
public final class CachedRecentVenue {
    @Attribute(.unique) public var id: String
    public var slug: String
    public var name: String
    public var city: String
    public var countryCode: String
    public var payloadJSON: String
    public var lastViewedAt: Date

    public init(
        id: String,
        slug: String,
        name: String,
        city: String,
        countryCode: String,
        payloadJSON: String,
        lastViewedAt: Date = Date()
    ) {
        self.id = id
        self.slug = slug
        self.name = name
        self.city = city
        self.countryCode = countryCode
        self.payloadJSON = payloadJSON
        self.lastViewedAt = lastViewedAt
    }
}

@Model
public final class CachedAccountProfile {
    @Attribute(.unique) public var userID: String
    public var username: String
    public var displayName: String?
    public var role: String
    public var isBanned: Bool
    public var cachedAt: Date

    public init(
        userID: String,
        username: String,
        displayName: String?,
        role: String,
        isBanned: Bool,
        cachedAt: Date = Date()
    ) {
        self.userID = userID
        self.username = username
        self.displayName = displayName
        self.role = role
        self.isBanned = isBanned
        self.cachedAt = cachedAt
    }
}

public enum RhyviaCacheBounds {
    public static let maxCachedSongs = 500
    public static let maxCachedVenues = 50
    public static let gamesTTLSeconds: TimeInterval = 24 * 60 * 60
}

@ModelActor
public actor RhyviaCacheStore {
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([CachedGame.self, CachedRecentVenue.self, CachedAccountProfile.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [config])
    }

    public func wipeAccountScopedData() throws {
        try modelContext.delete(model: CachedAccountProfile.self)
        try modelContext.save()
    }
}
