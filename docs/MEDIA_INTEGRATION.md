# RHYVIA Apple Media Integration (`M8.6`)

> Scope: Native iOS 17+ / iPadOS 17+ / macOS 14+ (`RhyviaKit` Swift 6) integration with RHYVIA M8 Media Infrastructure (Cloudflare R2 direct presigned uploads, Cloudflare Image Resizing variants, and private-safe client caching).
>
> **Out of Scope in This Build:** Problem-report media attachment uploads (`report_media`) are intentionally disabled in UI and blocked in `MediaUploadStore` until a separately approved milestone enables them.

---

## 1. Media API Contract (`m8-media-contract-golden.v1.json`)

The Apple client shares byte-identical contract fixtures with Backend, Web, and Android:
- `Packages/RhyviaKit/Tests/RhyviaCoreTests/Fixtures/m8-media-contract-golden.v1.json`
- `Packages/RhyviaKit/Tests/RhyviaNetworkingTests/Fixtures/m8-media-contract-golden.v1.json`

### Endpoints (`RhyviaEnvironment` on `webOrigin`)

| Operation | Method & Path | Auth | Notes |
| :--- | :--- | :--- | :--- |
| Authorize upload | `POST /api/v1/media/upload-authorizations` | `Authorization: Bearer <accessToken>` | Returns `201 Created` with `mediaId`, `objectKey`, `status: "pending_upload"`, and short-lived presigned R2 `PUT` grant. |
| Direct byte upload | `PUT <grant.url>` | **None (presigned query only)** | Sends **ONLY** `grant.headers` (e.g. `Content-Type`). Explicitly blocks `Authorization`, `apikey`, `Cookie`, and `X-Rhyvia-*` headers, with `httpShouldHandleCookies = false`. |
| Complete upload | `POST /api/v1/media/{mediaId}/complete` | `Authorization: Bearer <accessToken>` | Server validates uploaded bytes, strips/verifies metadata, promotes status to `ready`, and returns `canonicalUrl` + `variants` (`idempotentReplay: true` on safe replay). |
| Resolve media URL | `GET /api/v1/media/{mediaId}/url?variant={thumb\|card\|detail}` | Optional for public; Bearer required for private | Public returns immutable CDN variant URL; private returns short-lived signed URL or `403 FORBIDDEN`. |
| Delete media | `DELETE /api/v1/media/{mediaId}` | `Authorization: Bearer <accessToken>` | Returns `200 OK` (`deletionStatus: "deleted"`) or `202 Accepted` (`deletionStatus: "queued"`, `retryable: true`). Missing object returns idempotent `200 deleted`. |

### Variant & Upload Size Policy (`MediaPolicy`)

| Purpose | Visibility | Approved Variants | Max Client Prep Dimension | Max Upload Bytes | Allowed MIME Types |
| :--- | :--- | :--- | :---: | :---: | :--- |
| `avatar` | `public` | `thumb` (240px), `card` (640px) | `640 px` | `4 MB` (`4,194,304`) | `image/jpeg`, `image/png`, `image/webp`, `image/avif` |
| `venue_photo` | `public` | `thumb` (240px), `card` (640px), `detail` (1600px) | `1600 px` | `8 MB` (`8,388,608`) | `image/jpeg`, `image/png`, `image/webp`, `image/avif` |
| `report_media` (contract-only, UI disabled) | `private` | `card` (640px), `detail` (1600px) | `1600 px` | `8 MB` (`8,388,608`) | `image/jpeg`, `image/png`, `image/webp`, `image/avif` |

### Surface-to-Variant Mapping (`VenuePhotoStripView.swift`)

- **Profile avatars (`MediaAvatarImageView`):** `.thumb` (`240px`), falling back to `.card` -> `.detail` -> legacy `avatar_url`.
- **Venue photo strips (`VenuePhotoStripView`):** `.card` (`640px`), falling back to `.detail` -> `.thumb` -> legacy `media_url`.
- **Full-screen photo inspection (`VenuePhotoDetailPreviewSheet`):** `.detail` (`1600px`), falling back to `.card` -> `.thumb` -> legacy `media_url`.
- **Backwards compatibility:** `PublicVenuePhoto` adds optional `mediaID` (`media_id`) and `variants` (`MediaVariantMap?`) while preserving existing initializers and legacy `media_url` fallback.

---

## 2. Upload Lifecycle & State Machine (`MediaUploadStore`)

1. **Duplicate-submission lock:** `startUpload` and `retry` reject concurrent calls while `isInFlight` is true (`.conflict`) without disrupting active upload state.
2. **Native client preparation (`NativeImagePreparer`):**
   - Validates non-empty input and guards against decompression bombs (`<= 8192 px` per edge, `<= 25 MP` total pixels) via `CGImageSourceCopyPropertiesAtIndex` before pixel decoding.
   - Decodes bounded thumbnails using `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailWithTransform: true` so EXIF orientation is baked into upright pixels.
   - Re-encodes clean PNG (when alpha is present and fits within budget) or JPEG (stepping quality `0.85 -> 0.75 -> 0.65 -> 0.55` as needed) via `CGImageDestination` without copying source metadata, stripping EXIF, GPS, TIFF, and IPTC tags before bytes leave the device.
3. **Pipeline execution (`MediaAPIClient.uploadMediaPipeline`):**
   - `.preparing` -> `.authorizing` (`POST /upload-authorizations`) -> `.uploading(progress)` (`PUT <grant.url>`) -> `.finalizing` (`POST /{mediaId}/complete`) -> `.succeeded(MediaCompleteUploadResponse)`.
   - Zero silent fallback: any HTTP, storage, or decode failure surfaces as `.failed(AppError)`.
4. **Cooperative cancellation:** `store.cancel()` or structured `Task.cancel()` bumps `uploadGeneration`, cancels the active Swift `Task`, propagates `CancellationError` out of `URLSession`, and returns state cleanly to `.idle`.

---

## 3. Failure, Idempotency & Retry Behavior

| Failure Scenario | HTTP Status | `CanonicalErrorCode` | `retryable` | Client Behavior |
| :--- | :---: | :--- | :---: | :--- |
| Invalid MIME / size / payload | `400` | `.validationError` | `false` | Surface actionable error; do not auto-retry. |
| Missing/expired user session | `401` | `.unauthenticated` | `false` | Prompt sign-in / refresh session. |
| Ownership mismatch or private media access denial | `403` | `.forbidden` | `false` | Surface denial; never cache response. |
| Missing storage object on complete | `404` | `.notFound` | `false` | Surface error; user must re-upload. |
| Expired presigned upload authorization | `410` (or `UPLOAD_EXPIRED` / R2 expired `403`) | `.uploadExpired` | `true` | `MediaUploadStore.retry(session:)` automatically **rotates `clientRequestID`** and requests a fresh upload authorization. |
| Transient network / 5xx / R2 5xx | `5xx` / transport error | `.unavailable` | `true` | `MediaUploadStore.retry(session:)` **preserves the same `clientRequestID`** so backend completion remains idempotent. |
| Deletion queued for retry | `202` | — (`deletionStatus: .queued`) | `true` | Surface queued status; safe to re-issue idempotent `DELETE`. |
| Duplicate completion | `200` | — (`idempotentReplay: true`) | — | Treated as canonical success. |

`SupabaseErrorMapper` maps both HTTP `410` and structured `UPLOAD_EXPIRED` signals to `CanonicalErrorCode.uploadExpired` with `retryable: true`.

---

## 4. Caching & Privacy Behavior (`MediaImageCache` + `PrivacyInfo.xcprivacy`)

- **Bounded in-memory cache (`MediaImageCache` actor):**
  - Default ceiling: `128` entries / `32 MB` with deterministic LRU eviction.
  - **Strict private-media exclusion:** Refuses to cache any entry with `visibility == .privateVisibility` or any URL/key containing signed/token query markers (`X-Amz-Signature`, `X-Amz-Credential`, `X-Amz-Security-Token`, `X-Amz-Algorithm`, `token=`, `sig=`, `signature=`, `r2.cloudflarestorage.com`).
  - `MediaVariantImageView` sets `URLRequest.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData` for non-cacheable/private URLs.
- **Lifecycle clearing (`ProfileAndAccountStore`):**
  - On **sign-out**, **account switch (`syncSession`)**, and **confirmed account deletion** (never on failed deletion), the app clears `MediaImageCache.clearAll()`, clears `URLCache.shared.removeAllCachedResponses()`, and resets `MediaUploadStore`.
- **Privacy manifest & ATS compliance (`Rhyvia/PrivacyInfo.xcprivacy`, `Rhyvia/Info.plist`):**
  - `NSPrivacyCollectedDataTypePhotosorVideos` is already declared in `Rhyvia/PrivacyInfo.xcprivacy` (linked to user, non-tracking, `AppFunctionality`).
  - `NSCameraUsageDescription` and `NSPhotoLibraryUsageDescription` are already declared in `Rhyvia/Info.plist`.
  - **Zero undeclared Required-Reason APIs:** `NativeImagePreparer` uses in-memory `CoreGraphics` + `ImageIO` only; zero `FileManager` timestamp, `DiskSpace`, `SystemBootTime`, or `ActiveKeyboards` calls were introduced.
  - **Zero ATS exceptions:** All API calls and presigned R2 `PUT` uploads enforce `https://`; no `NSAppTransportSecurity` relaxation is added.

---

## 5. Configuration & Required Staging/Production Resources

### Apple Build Configuration (`Config/Dev.xcconfig`, `Config/Staging.xcconfig`, `Config/Prod.xcconfig`)

- `RHYVIA_WEB_ORIGIN`: HTTPS origin hosting `/api/v1/media/*` (e.g., `https://rhyvia-staging.vercel.app` for Staging, `https://rhyvia.app` for Release).
- `RHYVIA_SUPABASE_URL` & `RHYVIA_SUPABASE_ANON_KEY`: Required for user authentication tokens (`Authorization: Bearer <accessToken>`).
- Zero Cloudflare R2 secrets or bucket credentials are ever embedded in Apple configs or binaries.

### Required Cloudflare & Backend Resources for Live Staging Verification

Before running live end-to-end upload/delivery tests against Staging, the backend environment requires:
1. **Cloudflare R2 buckets:** Dedicated staging public and private buckets (e.g. `rhyvia-media-staging` + private bucket) with CORS rules allowing `PUT` from native/web upload flows and lifecycle cleanup rules for expired `pending_upload` objects.
2. **Cloudflare Custom Domain + Image Resizing:** Public media CDN domain (e.g. `media-staging.rhyvia.app`) with `/cdn-cgi/image/...` transformations enabled (`width`, `height`, `fit=scale-down`, `format=auto`, `quality`, `metadata=none`).
3. **Backend environment variables (server-only):** R2 account ID, scoped R2 API access key ID & secret access key, bucket names, public media base URL, and Supabase service credentials for `/api/v1/media/*` routes and deletion outbox worker.

---

## 6. Apple-Specific Notes & Limitations

- **Zero third-party media SDKs:** Implemented purely with Apple system frameworks (`Foundation`, `CoreGraphics`, `ImageIO`, `SwiftUI`, `Observation`) to keep binary footprint minimal and avoid third-party privacy manifest surprises.
- **ImageIO output formats:** `NativeImagePreparer` outputs clean JPEG or PNG (`image/jpeg`, `image/png`) because `ImageIO` WebP/AVIF encoding availability varies across OS versions and hardware encoders; Cloudflare Image Resizing serves `format=auto` (AVIF/WebP) on delivery.
- **macOS `swift test` + iOS Simulator parity:** All `RhyviaCore`, `RhyviaNetworking`, and `RhyviaAppShell` media types compile cleanly under Swift 6 strict concurrency (`-strict-concurrency=complete`) on both macOS 14+ and iOS 17+/18 Simulators (`#if canImport(UIKit)` / `#elseif canImport(AppKit)` guards).
- **Upload progress granularity:** `HTTPDataLoader` uses `URLSession.data(for:)` for testable Swift 6 structured concurrency; progress reports discrete pipeline milestones (`authorizing` -> `uploading(0.15)` -> `uploading(1.0)` -> `finalizing`) rather than byte-stream `URLSessionTaskDelegate` callbacks.
