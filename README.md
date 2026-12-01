# RHYVIA Apple (`rhyvia-apple`)

Native Swift 6 + SwiftUI application for RHYVIA on iPhone and iPad (`iOS 17.0+` / `iPadOS 17.0+`).

- **Independent Repository:** Integrates with `/srv/antigravity/maimap` via versioned contracts (`docs/api/openapi.yaml` and `docs/api/SUPABASE_CONTRACTS.md`).
- **Canonical Production Domain:** `https://rhyvia.app` (`https://staging.rhyvia.app` staging, `http://localhost:3000` local dev).
- **Provisional Bundle Identifier:** `app.rhyvia.apple` *(verify Apple Developer Portal ownership before registering)*.
- **CI Environment:** GitHub Actions hosted macOS runners (`macos-15`, pinned `Xcode_16.4.app`, Swift 6 strict concurrency `complete`).

## Milestone M1 Scope

- Native Swift 6 modular package (`Packages/RhyviaKit`: `RhyviaCore`, `RhyviaDesignSystem`, `RhyviaNetworking`, `RhyviaAuth`, `RhyviaPersistence`, `RhyviaAppShell`).
- Daylight & Night Editorial Cartography design system and adaptive iPhone (`TabView`) / iPad (`NavigationSplitView` + keyboard shortcuts) navigation shell.
- Secure PKCE authentication foundation (`ASWebAuthenticationSession` + Apple Keychain `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` token storage).
- `/api/v1/meta` version compatibility gate client & golden fixture tests.
- `SwiftData` `@ModelActor` bounded read-through cache foundation with account-scoped wipe.
- `PrivacyInfo.xcprivacy`, `Info.plist`, Associated Domains (`applinks:rhyvia.app`), and zero-secret `.xcconfig` templates.

> **Host Limitation Notice:** This repository was authored on a Linux workspace that cannot run Xcode or iOS/iPadOS simulators. Compilation, Swift 6 concurrency checks, and simulator tests **must execute on GitHub Actions `macos-15`** (or a macOS machine). Full Games, Songs, Maps, Venues, Forum, Moderation, and Push features belong to Milestones M2–M6.

See [docs/ARCHITECTURE.md](./docs/ARCHITECTURE.md) and [docs/DEPENDENCY_UPGRADES.md](./docs/DEPENDENCY_UPGRADES.md).
