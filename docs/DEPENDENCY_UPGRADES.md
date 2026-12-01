# Dependency Pinning & Upgrade Procedure (`rhyvia-apple`)

1. **Exact Version Pinning:** External Swift Packages are pinned to exact tags in `project.yml` and `Packages/RhyviaKit/Package.swift` (and locked via `Package.resolved` on macOS CI):
   - `supabase-swift`: exact `2.55.8` (production v2.x; defer v3 alpha until GA).
   - `maplibre-gl-native-distribution`: exact `7.0.0` (wired for M3 map rendering).
2. **Toolchain Pinning:** GitHub Actions `macos-15` workflows pin `/Applications/Xcode_16.4.app/Contents/Developer` explicitly. Never rely on floating `latest` Xcode defaults.
3. **Upgrade Steps:**
   1. Bump one package version per PR.
   2. Regenerate `Package.resolved` on macOS / CI and inspect Privacy Manifest (`PrivacyInfo.xcprivacy`) requirements for any new Required Reason APIs.
   3. Pass `apple-pr.yml` across SwiftLint, Swift 6 strict concurrency, and both iPhone & iPad simulators.
