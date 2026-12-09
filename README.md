# RHYVIA Apple (`rhyvia-apple`)

Native Swift 6 + SwiftUI application for RHYVIA on iPhone and iPad (`iOS 17.0+` / `iPadOS 17.0+`).

- **Independent Repository:** Integrates with `/srv/antigravity/maimap` via versioned contracts (`docs/api/openapi.yaml` and `docs/api/SUPABASE_CONTRACTS.md`).
- **Canonical Production Domain:** `https://rhyvia.fishu.io.vn` (`https://rhyvia-staging.vercel.app` staging, `http://localhost:3000` local dev).
- **Provisional Bundle Identifier:** `app.rhyvia.apple` *(verify Apple Developer Portal ownership before registering)*.
- **CI Environment:** GitHub Actions hosted macOS runners (`macos-15`, pinned `Xcode_16.4.app`, Swift 6 strict concurrency `complete`).

## Milestone M1 Scope

- Native Swift 6 modular package (`Packages/RhyviaKit`: `RhyviaCore`, `RhyviaDesignSystem`, `RhyviaNetworking`, `RhyviaAuth`, `RhyviaPersistence`, `RhyviaAppShell`).
- Daylight & Night Editorial Cartography design system and adaptive iPhone (`TabView`) / iPad (`NavigationSplitView` + keyboard shortcuts) navigation shell.
- Secure PKCE authentication foundation (`ASWebAuthenticationSession` + Apple Keychain `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` token storage).
- `/api/v1/meta` version compatibility gate client & golden fixture tests.
- `SwiftData` `@ModelActor` bounded read-through cache foundation with account-scoped wipe.
- `PrivacyInfo.xcprivacy`, `Info.plist`, Associated Domains (`applinks:rhyvia.fishu.io.vn`), and zero-secret `.xcconfig` templates.

> **Milestone M2 Implemented:** Games Directory, Song & Chart DB (`GET /api/songs` search, facets, sorting, pagination, chart details), YouTube gameplay query parity (`YoutubeQueryBuilder`), and SwiftData `@ModelActor` bounded offline cache (500-song deterministic LRU + cascade chart cleanup + 24h games TTL). See [docs/M2_CATALOG_AND_CACHE.md](./docs/M2_CATALOG_AND_CACHE.md). Compilation, Swift 6 concurrency checks, and iPhone/iPad simulator tests execute on GitHub Actions `macos-15`. Full Maps, Venues, Forum, Moderation, and Push features belong to Milestones M3-M6.

See [docs/ARCHITECTURE.md](./docs/ARCHITECTURE.md) and [docs/DEPENDENCY_UPGRADES.md](./docs/DEPENDENCY_UPGRADES.md).

## License, Trademarks & Third-Party Notices

- **Code License:** [Apache License 2.0](LICENSE) applies to RHYVIA's original source code in this repository. See [NOTICE](NOTICE).
- **Trademarks:** RHYVIA's name, logos, and app icons are **not** granted under Apache-2.0. See [TRADEMARKS.md](TRADEMARKS.md).
- **Third-Party Notices:** Third-party Swift packages (including MapLibre Native iOS BSD-2-Clause and `supabase-swift` MIT) and Apple SDKs retain their own licenses. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Full transitive `Package.resolved` license auditing is required on the first successful `macos-15` CI run, and an in-app Open Source Licenses screen is required before M7 App Store release.
- **Contributing:** DCO sign-off (`git commit -s`) is required. See [CONTRIBUTING.md](CONTRIBUTING.md) and [DCO.md](DCO.md).
