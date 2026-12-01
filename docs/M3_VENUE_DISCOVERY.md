# RHYVIA Apple — M3.5 Cabinet-Aware Venue Discovery Contract & Architecture

## 1. Backend API Contract (M3.2 Authoritative Reference)

All public venue discovery endpoints run against `RhyviaEnvironment.webOrigin` with `security: []`:

- **`GET /api/venues/bounds`**: `minLat`, `maxLat`, `minLng`, `maxLng` (supports antimeridian crossing where `minLng > maxLng`), `games`, `verifiedOnly`, `workingOnly`, `minCabinets`, `status`, `q`, `limit` (`1..500`). Returns `{ venues, configured, meta: { count, totalInBounds, truncated, limit } }`.
- **`GET /api/venues/nearby`**: `lat`, `lng`, `radiusKm` (`1..250`), plus shared filter parameters. Returns `{ venues, configured, meta: { lat, lng, radiusKm, count, limit, offset } }` with `distance_km`.
- **`GET /api/venues/{slug}`**: Client-side slug regex validation (`^[a-z0-9]+(?:-[a-z0-9]+)*$`, `1..80` chars) before dispatch. Returns public `{ venue, games, cabinets, photos }` with zero private moderation fields or reporter identities.
- **`GET /api/v1/meta`**: Supplies dynamic OpenFreeMap `mapStyles.light` and `mapStyles.dark` URLs with safe fallbacks (`https://tiles.openfreemap.org/styles/liberty` and `.../dark`).
- **Rate Limits & Errors**: `429` parses `Retry-After` without blind immediate retries; previously loaded venues remain visible marked stale. `configured: false` or `503` renders explicit unconfigured / recoverable error states.

## 2. Deterministic Clustering Parity (`CabinetClusterEngine` v1)

Implemented in `Packages/RhyviaKit/Sources/RhyviaCore/CabinetClusterEngine.swift` and verified directly against the shared `venue-clustering-golden.v1.json` fixture (14 scenarios + input-order invariance):

- Web Mercator projection (`tileSize = 512`, `maxLat = 85.05112878`), `clusterPixelRadius = 52`, `individualMinZoom = 14`, `colocatedDistanceMeters = 15`, 0.5-step zoom quantization (`jsRound = floor(x + 0.5)`).
- UTF-8 32-bit FNV-1a cluster IDs (`cluster:<8-hex>`) using Swift wrapping multiplication (`&*`).
- UTF-16 codepoint ordering matching JavaScript `<` string comparison.
- Antimeridian-safe circular-mean longitude centroid and bounds.
- Inventory semantics: `confirmed` -> numeric (`999+` when `>= 1000`), `zero_confirmed` -> `0` (verified only), `unknown` -> `?` (never `0`, tracked separately in `unknownInventoryVenueCount`).
- Freshness separation: `verified_at` (Moderator verified) and `last_inventory_confirmed_at` (Inventory confirmed) always rendered separately.
- Truncation honesty: `meta.truncated == true` sets `isExhaustive = false` and surfaces an explicit zoom-in warning.

## 3. SwiftData Caching, Swift 6 Strict Concurrency, & Native MapLibre

- **SwiftData (`RhyviaCacheStore` `@ModelActor`)**:
  - `CachedViewportVenue`: bounded LRU cap **500**, **5-minute** freshness TTL, strips caller-relative `distance_km` so zero user coordinates are persisted, supports antimeridian-safe spatial fallback.
  - `CachedRecentVenue`: bounded LRU cap **50**, **15-minute** freshness TTL, stores public `PublicVenueDetailResponse` JSON only.
  - Monotonic `fetchedAt` guard prevents stale writes from overwriting newer cached snapshots.
- **Swift 6 Concurrency & Lifecycle**:
  - `VenueDiscoveryStore` is `@MainActor @Observable`; cancels superseded viewport and detail `Task`s and verifies monotonic `searchSequence` / `detailSequence` before mutating state.
  - Background scene transition cancels in-flight debounced/viewport tasks cleanly.
- **One-Shot Foreground Location**:
  - `CoreLocationOneShotProvider` uses `requestWhenInUseAuthorization()` + `requestLocation()` only (zero `NSLocationAlwaysAndWhenInUseUsageDescription`, zero background tracking, zero continuous updates).
- **Native MapLibre Native (`RhyviaMapLibreView`)**:
  - Isolated in the iOS app target (`Rhyvia/App/RhyviaMapLibreView.swift`) so `RhyviaKit` stays 100% cross-platform testable on macOS via `swift test`.
  - Uses `MLNShapeSource` (`options: nil`, zero internal clustering) + `MLNCircleStyleLayer` + `MLNSymbolStyleLayer`, preserves MapLibre/OpenFreeMap attribution, and adapts automatically to iPhone compact (`TabView` + Map/List toggle) and iPad regular (`NavigationSplitView` + side-by-side sidebar & live map).
