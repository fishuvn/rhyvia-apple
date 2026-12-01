# Apple Architecture (`rhyvia-apple`)

## Swift 6 Modular Package Graph (`Packages/RhyviaKit`)

- `Rhyvia` (App target) -> `RhyviaAppShell`, `RhyviaDesignSystem`, `RhyviaAuth`, `RhyviaNetworking`, `RhyviaPersistence`, `RhyviaCore`
- `RhyviaAppShell` -> `RhyviaDesignSystem`, `RhyviaAuth`, `RhyviaNetworking`, `RhyviaCore`
- `RhyviaAuth` -> `RhyviaNetworking`, `RhyviaCore`
- `RhyviaNetworking` -> `RhyviaCore`
- `RhyviaPersistence` -> `RhyviaCore`
- `RhyviaDesignSystem` -> `RhyviaCore`

All targets compile under Swift 6 language mode with `SWIFT_STRICT_CONCURRENCY = complete`.

## Security & Privacy Invariants

1. **Keychain Isolation:** Auth sessions persist strictly with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (never `UserDefaults`, never iCloud Keychain sync).
2. **Foreground-Only Location:** `Info.plist` declares `NSLocationWhenInUseUsageDescription` only — never `NSLocationAlwaysAndWhenInUseUsageDescription` and never `NSUserTrackingUsageDescription`.
3. **ATS Compliance:** Zero `NSAllowsArbitraryLoads` exceptions in production builds.
4. **Unverified Backend Assumptions (M0 Staging Pending):** `GET /api/v1/meta`, OAuth redirect allowlists (`PRE-05`), and AASA Team ID (`PRE-09`) remain pending staging/owner configuration.
