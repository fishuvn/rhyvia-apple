# Third-Party Notices — RHYVIA Apple (`rhyvia-apple`)

RHYVIA's own original code in this repository is licensed under **Apache-2.0** (see [LICENSE](./LICENSE) and [NOTICE](./NOTICE)). Third-party Swift packages, Apple platform SDKs, fonts, and external map services retain their original licenses below and are **not** relicensed under RHYVIA's Apache-2.0 grant.

> **macOS CI Audit Gate (Required on First Successful `macos-15` Run):** Because `Package.resolved` is generated during Xcode/SPM resolution on macOS, the complete transitive Swift package dependency graph must be audited and appended here on the first successful GitHub Actions `macos-15` CI run. An in-app Settings -> Open Source Licenses screen is required before Milestone M7 App Store release.

---

## 1. Declared External Swift Packages (`project.yml`)

| Package | Pinned Version | License | Scope | Notes |
| :--- | :---: | :--- | :--- | :--- |
| `supabase/supabase-swift` | `2.55.8` | MIT (+ transitive Apache-2.0 packages such as `swift-crypto` / `swift-http-types`) | Runtime | Audit complete transitive list once `Package.resolved` is generated on `macos-15`. |
| `maplibre/maplibre-gl-native-distribution` | `7.0.0` | BSD-2-Clause (+ bundled C++ third-party notices) | Runtime XCFramework | Preserve MapLibre BSD-2-Clause & upstream C++ notices in Settings -> Open Source Licenses before App Store release. |

## 2. Apple Platform Frameworks & CI Tooling

- **Apple System Frameworks** (`SwiftUI`, `SwiftData`, `Security`, `CryptoKit`, `AuthenticationServices`, `CoreLocation`, `AVFoundation`): Subject to Apple SDK License Agreements; not licensed under RHYVIA's Apache-2.0 grant.
- **CI-Only Tooling (`macos-15`):** `XcodeGen` (MIT) and `SwiftLint` (MIT) — build/lint time only, not embedded in app binaries.

## 3. Planned Fonts & Map Data (M2–M3)

- **Typography (Planned M2):** `Bricolage Grotesque`, `Public Sans`, and `JetBrains Mono` are governed by **SIL Open Font License 1.1 (OFL-1.1)** and must retain OFL notices when bundled.
- **Map Data (Planned M3):** OpenFreeMap vector styles render **OpenStreetMap** data (© OpenStreetMap contributors, **ODbL 1.0** — `https://www.openstreetmap.org/copyright`), requiring visible map attribution on map screens.
