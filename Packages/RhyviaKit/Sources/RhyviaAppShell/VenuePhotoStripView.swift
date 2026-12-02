import SwiftUI
import RhyviaCore
import RhyviaDesignSystem
import RhyviaNetworking
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum MediaDisplaySurface: Equatable, Sendable {
    case avatar
    case venuePhotoStrip
    case venuePhotoDetail

    public var preferredVariant: MediaImageVariant {
        switch self {
        case .avatar: .thumb
        case .venuePhotoStrip: .card
        case .venuePhotoDetail: .detail
        }
    }
}

/// Variant-aware horizontal strip for public venue photos.
/// Loads `.card` variants in the strip and `.detail` variants inside the detail preview sheet.
/// Never handles problem-report attachments.
public struct VenuePhotoStripView: View {
    @State private var selectedPhoto: PublicVenuePhoto?
    private let photos: [PublicVenuePhoto]
    private let imageCache: MediaImageCache
    private let loader: any HTTPDataLoader

    public init(
        photos: [PublicVenuePhoto],
        imageCache: MediaImageCache = .shared,
        loader: any HTTPDataLoader = URLSession.shared
    ) {
        self.photos = photos
        self.imageCache = imageCache
        self.loader = loader
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Photos (\(photos.count))")
                .font(.headline)
            if photos.isEmpty {
                Text("No venue photos yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(photos) { photo in
                            photoCard(photo)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .sheet(item: $selectedPhoto) { photo in
            VenuePhotoDetailPreviewSheet(
                photo: photo,
                imageCache: imageCache,
                loader: loader
            )
        }
    }

    private func photoCard(_ photo: PublicVenuePhoto) -> some View {
        let cardURL = photo.displayURL(preferred: MediaDisplaySurface.venuePhotoStrip.preferredVariant)
        let label = photo.caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        let accessibilityText = (label?.isEmpty == false ? label : nil) ?? "Venue \(photo.photoType) photo"

        return Button {
            selectedPhoto = photo
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                MediaVariantImageView(
                    urlString: cardURL,
                    visibility: .publicVisibility,
                    accessibilityLabel: accessibilityText,
                    imageCache: imageCache,
                    loader: loader
                )
                .frame(width: 180, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                if let caption = label, !caption.isEmpty {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .frame(width: 180, alignment: .leading)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Inspect photo: \(accessibilityText)")
    }
}

public struct VenuePhotoDetailPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let photo: PublicVenuePhoto
    private let imageCache: MediaImageCache
    private let loader: any HTTPDataLoader

    public init(
        photo: PublicVenuePhoto,
        imageCache: MediaImageCache = .shared,
        loader: any HTTPDataLoader = URLSession.shared
    ) {
        self.photo = photo
        self.imageCache = imageCache
        self.loader = loader
    }

    public var body: some View {
        let detailURL = photo.displayURL(preferred: MediaDisplaySurface.venuePhotoDetail.preferredVariant)
        let caption = photo.caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        let altText = (caption?.isEmpty == false ? caption : nil) ?? "Venue photo detail"

        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    MediaVariantImageView(
                        urlString: detailURL,
                        visibility: .publicVisibility,
                        accessibilityLabel: altText,
                        imageCache: imageCache,
                        loader: loader
                    )
                    .frame(maxWidth: .infinity, minHeight: 240, maxHeight: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    if let caption, !caption.isEmpty {
                        Text(caption)
                            .font(.body)
                    }
                    StatusPill(label: photo.photoType.capitalized, tone: .healthy)
                }
                .padding(16)
            }
            .navigationTitle("Venue Photo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Variant-aware circular avatar view that always prefers the `.thumb` variant.
public struct MediaAvatarImageView: View {
    private let variants: MediaVariantMap?
    private let fallbackURL: String?
    private let displayName: String
    private let size: CGFloat
    private let imageCache: MediaImageCache
    private let loader: any HTTPDataLoader

    public init(
        variants: MediaVariantMap? = nil,
        fallbackURL: String? = nil,
        displayName: String = "",
        size: CGFloat = 44,
        imageCache: MediaImageCache = .shared,
        loader: any HTTPDataLoader = URLSession.shared
    ) {
        self.variants = variants
        self.fallbackURL = fallbackURL
        self.displayName = displayName
        self.size = size
        self.imageCache = imageCache
        self.loader = loader
    }

    public var resolvedAvatarURL: String? {
        if let variants {
            return variants.pickDisplayURL(
                preferred: MediaDisplaySurface.avatar.preferredVariant,
                fallbackURL: fallbackURL
            )
        }
        let trimmed = fallbackURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    public var body: some View {
        Group {
            if let urlString = resolvedAvatarURL {
                MediaVariantImageView(
                    urlString: urlString,
                    visibility: .publicVisibility,
                    accessibilityLabel: displayName.isEmpty ? "User avatar" : "\(displayName) avatar",
                    imageCache: imageCache,
                    loader: loader
                )
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(displayName.isEmpty ? "Default user avatar" : "\(displayName) default avatar")
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

public struct MediaVariantImageView: View {
    private enum LoadPhase {
        case loading
        case loaded(Image)
        case missing
        case failed
    }

    @State private var phase: LoadPhase = .loading
    @State private var reloadToken = 0
    private let urlString: String?
    private let visibility: MediaVisibility
    private let accessibilityLabel: String
    private let imageCache: MediaImageCache
    private let loader: any HTTPDataLoader

    public init(
        urlString: String?,
        visibility: MediaVisibility = .publicVisibility,
        accessibilityLabel: String,
        imageCache: MediaImageCache = .shared,
        loader: any HTTPDataLoader = URLSession.shared
    ) {
        self.urlString = urlString
        self.visibility = visibility
        self.accessibilityLabel = accessibilityLabel
        self.imageCache = imageCache
        self.loader = loader
    }

    public var body: some View {
        ZStack {
            Color.secondary.opacity(0.1)
            switch phase {
            case .loading:
                ProgressView()
                    .accessibilityLabel("Loading \(accessibilityLabel)")
            case .loaded(let image):
                image
                    .resizable()
                    .scaledToFill()
                    .accessibilityLabel(accessibilityLabel)
            case .missing:
                missingPlaceholder
            case .failed:
                failedPlaceholder
            }
        }
        .task(id: "\(urlString ?? "")|\(reloadToken)") {
            await loadImage()
        }
    }

    private var missingPlaceholder: some View {
        VStack(spacing: 6) {
            Image(systemName: "photo")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text("No photo")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(accessibilityLabel) unavailable")
    }

    private var failedPlaceholder: some View {
        VStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle")
                .font(.title3)
                .foregroundStyle(RhyviaColor.amber)
            Text("Failed to load")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Retry") {
                reloadToken += 1
            }
            .font(.caption.weight(.medium))
            .buttonStyle(.bordered)
        }
        .padding(8)
    }

    private func loadImage() async {
        guard let trimmed = urlString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = URL(string: trimmed),
              ["https", "http"].contains(url.scheme?.lowercased() ?? "") else {
            phase = .missing
            return
        }
        phase = .loading
        let canCache = MediaImageCache.isCacheable(url: url, visibility: visibility)
        if canCache, let cached = await imageCache.data(forKey: trimmed), let image = Self.decodePlatformImage(cached) {
            phase = .loaded(image)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.cachePolicy = canCache ? .useProtocolCachePolicy : .reloadIgnoringLocalAndRemoteCacheData
        do {
            let (data, response) = try await loader.data(for: request)
            guard !Task.isCancelled else { return }
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let image = Self.decodePlatformImage(data) else {
                phase = .failed
                return
            }
            if canCache {
                await imageCache.store(data, forKey: trimmed, url: url, visibility: visibility)
            }
            phase = .loaded(image)
        } catch is CancellationError {
            return
        } catch {
            phase = .failed
        }
    }

    private static func decodePlatformImage(_ data: Data) -> Image? {
        #if canImport(UIKit)
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #elseif canImport(AppKit)
        guard let nsImage = NSImage(data: data) else { return nil }
        return Image(nsImage: nsImage)
        #else
        return nil
        #endif
    }
}
