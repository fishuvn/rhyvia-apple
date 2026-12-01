# RHYVIA Apple — Native iPhone & iPad Runtime QA Checklist (M3)

> **Honest Coverage Boundary:** GitHub Actions CI (`macos-15`, Xcode 16.4) verifies `SwiftLint --strict`, Swift 6 strict-concurrency `RhyviaKit` package tests (42 tests including `CabinetClusterEngine` golden parity, SwiftData offline parity, and HTTP 429 handling), and iPhone 16 (iOS 18) + iPad Pro 13-inch (iPadOS 18) `UIHostingController` simulator smoke tests. **Simulator smoke tests do NOT prove physical-device GPU tile performance, CoreLocation GPS hardware prompts, VoiceOver gestures, or live `staging.rhyvia.app` networking.** Complete every item below on real iPhone and iPad hardware against `https://staging.rhyvia.app` before release sign-off.

---

## 1. Prerequisites & Staging Build Launch

1. Confirm staging backend is live (`curl -fsSI https://staging.rhyvia.app/api/v1/meta`).
2. Configure staging-only values locally in `Config/Staging.xcconfig` (do **not** commit real keys):
   - `PRODUCT_BUNDLE_IDENTIFIER = app.rhyvia.apple.staging`
   - `RHYVIA_ENV_NAME = staging`
   - `RHYVIA_WEB_ORIGIN = https:/$()/staging.rhyvia.app`
   - `RHYVIA_SUPABASE_URL = https:/$()/<STAGING_PROJECT_REF>.supabase.co`
   - `RHYVIA_SUPABASE_ANON_KEY = <STAGING_SUPABASE_ANON_KEY>`
   - `RHYVIA_OAUTH_SCHEME = rhyvia-staging`
   - `RHYVIA_APNS_ENVIRONMENT = sandbox`
3. Regenerate Xcode project and run the **Staging** configuration on physical devices:
   ```bash
   xcodegen generate --spec project.yml
   open Rhyvia.xcodeproj
   ```
4. Target device matrix:
   - **Device A (Physical iPhone):** iOS 17+ / iOS 18 compact width (e.g. iPhone SE / iPhone 15 / iPhone 16).
   - **Device B (Physical iPad):** iPadOS 17+ / iPadOS 18 regular width (split-pane `NavigationSplitView` + Stage Manager / Split View resize).

---

## 2. Runtime Verification Checklist

Record **PASS / FAIL**, device model, iOS/iPadOS version, and screenshot/console evidence for each item.

### A. MapLibre GL Native (`MLNMapView`) & Vector Tile Rendering
- [ ] Cold launch `app.rhyvia.apple.staging` and open the Venues / Map tab.
- [ ] `MLNMapView` initializes cleanly with zero Metal/OpenGL crash or blank map surface.
- [ ] Live OpenFreeMap vector tiles load cleanly during pan, pinch-zoom, and rotation.
- [ ] Toggle iOS Appearance between Light Mode and Dark Mode: basemap switches cleanly between OpenFreeMap `liberty` and `dark`.
- [ ] MapLibre / OpenFreeMap attribution control remains visible and accessible above bottom sheets and safe-area insets.

### B. Cabinet Markers, Clusters, Co-Located Venues & Adaptive Layouts
- [ ] Individual venue markers display exact physical cabinet count (`12`, `4`, `999+` when `>= 1000`).
- [ ] Zooming out merges nearby venues into cabinet-aware clusters showing the **total cabinets across all venues in the cluster**.
- [ ] Tapping a cluster presents the cluster summary + member list; tapping **Zoom in** expands into individual pins.
- [ ] Co-located venues (within `15m`) stay grouped in a co-located cluster at zoom `>= 14` and allow selecting any individual venue cleanly.
- [ ] **iPhone (Compact):** Bottom sheet / Map-List toggle switches smoothly without losing selection or filter state; safe areas respected on notched & Dynamic Island screens.
- [ ] **iPad (Regular):** `NavigationSplitView` renders synchronized sidebar list beside the live `MLNMapView`; resizing in Split View / Slide Over preserves state cleanly.

### C. Unknown Inventory (`?`) vs Confirmed Zero (`0`) & Freshness Separation
- [ ] Unverified venue with `0` cabinets renders **`?`** (never `0`), contributes `0` to cluster totals, and surfaces unconfirmed venue count separately.
- [ ] Moderator-verified venue with `0` cabinets renders **`0`** with confirmed-zero badge, clearly distinct from `?`.
- [ ] Venue detail view separates `verified_at` (Moderator verified) and `last_inventory_confirmed_at` (Inventory confirmed) in distinct labeled rows.
- [ ] When `meta.truncated == true`, explicit truncation banner warns that counts are partial and advises zooming in.

### D. Search & Filter Parity with Web
- [ ] Select multiple games (e.g., `maimai DX`, `CHUNITHM`): marker cabinet counts, cluster totals, and list items recalculate identically to Web (`https://staging.rhyvia.app/map`).
- [ ] Toggle **Working only**, **Verified only**, and **Min cabinets**: results match Web and Android for the same viewport.
- [ ] Default status (`Open & temp closed`, omitted `status`) returns `active` + `temporarily_closed` and excludes `permanently_closed` in **both** bounds mode and `"Locate Me"` nearby mode (`M3.6-CONTRACT-01`).
- [ ] Explicit status filters (`Open only`, `Temporarily closed`, `Permanently closed`, `All`) match backend contract.
- [ ] Panning map displays **"Search this area"**; tapping refetches viewport bounds cleanly.

### E. One-Shot Foreground CoreLocation Permission & Failure Handling
- [ ] Confirm iOS **never** prompts for "Always" location authorization and `Info.plist` has zero `NSLocationAlwaysAndWhenInUseUsageDescription` or ATT tracking prompts.
- [ ] **Allow Once / Allow While Using (Precise):** Tapping **Locate Me** performs one-shot `requestLocation()`, centers map, fetches `/api/venues/nearby`, shows distances, and stops location hardware immediately (status-bar arrow clears).
- [ ] **Approximate Location:** Still centers gracefully and loads nearby venues without crashing.
- [ ] **Don't Allow:** Displays clear non-blocking explanation with manual pan/search fallback and Settings deep-link option.
- [ ] **Location Error / Airplane Mode GPS Failure:** Displays recoverable error without wiping existing map markers.

### F. Offline SwiftData Cache, Stale State & Network Recovery
- [ ] Browse a populated viewport and open at least 2 venue detail views online (populating SwiftData `CachedViewportVenue` & `CachedRecentVenue`).
- [ ] Enable **Airplane Mode**, force-quit app, and relaunch.
- [ ] Cached venues load from SwiftData with explicit offline/stale banner; `permanently_closed` venues remain excluded under default `.openAndTempClosed` filter; zero stale `distance_km` shown offline.
- [ ] Recently viewed venue detail opens offline with zero reporter/uploader PII.
- [ ] Background app during an in-flight viewport request -> confirm task cancels cleanly with zero Swift 6 concurrency crash or stale state mutation on foreground resume.
- [ ] Disable **Airplane Mode** and tap **Refresh / Retry**: fresh staging data clears stale banner smoothly.

### G. HTTP 429 Rate-Limit & `Retry-After` Behavior
- [ ] Trigger HTTP `429` with `Retry-After` against `/api/venues/bounds` or `/api/venues/nearby`.
- [ ] Existing venues remain visible marked stale (`isStaleData = true`); app does not silently wipe pins or mislabel rate limiting as offline.
- [ ] Parsed `Retry-After` wait time is surfaced clearly without automatic tight retry loops.

### H. Accessibility (VoiceOver, Dynamic Type, Reduce Motion, iPad Keyboard)
- [ ] Enable **VoiceOver**: verify every control, filter chip, cluster preview row, venue badge (`?` vs `0` vs numeric), and detail section has clear spoken labels (never color-only).
- [ ] Test **Dynamic Type** up to **Accessibility Extra Large (AX3–AX5)**: text wraps cleanly with zero truncated cabinet counts or overlapping controls.
- [ ] Enable **Reduce Motion**: map/sheet transitions respect reduced motion without abrupt layout glitches.
- [ ] On iPad with hardware keyboard: verify Tab / Arrow / Return / Escape focus navigation works across split-pane controls and sheets.

---

## 3. Sign-Off Record

| Field | Value |
| :--- | :--- |
| Tested Commit SHA | |
| Staging Origin Verified | `https://staging.rhyvia.app` |
| Physical iPhone Model / iOS Version | |
| Physical iPad Model / iPadOS Version | |
| Reviewer & Date | |
| Final Verdict (`PASS` / `FAIL`) | |
