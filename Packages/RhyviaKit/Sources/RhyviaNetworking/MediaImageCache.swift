import Foundation
import RhyviaCore

/// Bounded in-memory image cache for public media variants.
/// Explicitly refuses to cache private media or presigned/token-bearing URLs, and supports
/// deterministic per-key invalidation plus full clearing on sign-out, account switch, or deletion.
public actor MediaImageCache {
    public static let shared = MediaImageCache()

    private struct CacheEntry {
        let data: Data
        var lastAccessSequence: UInt64
    }

    private static let sensitiveMarkers: [String] = [
        "x-amz-signature",
        "x-amz-credential",
        "x-amz-security-token",
        "x-amz-algorithm",
        "token=",
        "sig=",
        "signature=",
        "r2.cloudflarestorage.com",
    ]

    public let maxEntries: Int
    public let maxBytes: Int

    private var storage: [String: CacheEntry] = [:]
    private var accessSequence: UInt64 = 0
    private var currentBytes: Int = 0

    public init(maxEntries: Int = 128, maxBytes: Int = 32 * 1024 * 1024) {
        self.maxEntries = max(1, maxEntries)
        self.maxBytes = max(1, maxBytes)
    }

    public var entryCount: Int {
        storage.count
    }

    public var totalBytes: Int {
        currentBytes
    }

    public static func isCacheable(url: URL, visibility: MediaVisibility) -> Bool {
        isCacheable(urlString: url.absoluteString, visibility: visibility)
    }

    public static func isCacheable(urlString: String, visibility: MediaVisibility) -> Bool {
        guard visibility == .publicVisibility else { return false }
        let lowered = urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowered.isEmpty else { return false }
        return !sensitiveMarkers.contains { lowered.contains($0) }
    }

    @discardableResult
    public func store(
        _ data: Data,
        forKey key: String,
        url: URL? = nil,
        visibility: MediaVisibility = .publicVisibility
    ) -> Bool {
        guard !data.isEmpty, data.count <= maxBytes else {
            return false
        }
        guard Self.isCacheable(urlString: key, visibility: visibility) else {
            return false
        }
        if let url, !Self.isCacheable(url: url, visibility: visibility) {
            return false
        }

        if let existing = storage[key] {
            currentBytes -= existing.data.count
        }
        accessSequence += 1
        storage[key] = CacheEntry(data: data, lastAccessSequence: accessSequence)
        currentBytes += data.count
        evictIfNeeded()
        return storage[key] != nil
    }

    public func data(forKey key: String) -> Data? {
        guard var entry = storage[key] else { return nil }
        accessSequence += 1
        entry.lastAccessSequence = accessSequence
        storage[key] = entry
        return entry.data
    }

    public func invalidate(key: String) {
        guard let removed = storage.removeValue(forKey: key) else { return }
        currentBytes = max(0, currentBytes - removed.data.count)
    }

    public func clearAll() {
        storage.removeAll(keepingCapacity: false)
        currentBytes = 0
        accessSequence = 0
    }

    private func evictIfNeeded() {
        while storage.count > maxEntries || currentBytes > maxBytes {
            guard let oldestKey = storage.min(by: { lhs, rhs in
                lhs.value.lastAccessSequence < rhs.value.lastAccessSequence
            })?.key else {
                break
            }
            invalidate(key: oldestKey)
        }
    }
}
