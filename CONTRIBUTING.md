# Contributing to RHYVIA Apple (`rhyvia-apple`)

Thank you for contributing to RHYVIA Apple.

## 1. License & DCO Sign-Off
- Contributions to this repository are licensed under **Apache-2.0** (see [LICENSE](./LICENSE) and [NOTICE](./NOTICE)).
- Contributors retain copyright to their own original work and grant the inbound license defined by **Apache-2.0 Section 5**.
- Every commit must include a Developer Certificate of Origin sign-off (`git commit -s`, see [DCO.md](./DCO.md)).

## 2. Scope & Security Rules
- Never commit signing certificates (`*.p12`), App Store Connect / APNs keys (`*.p8`), provisioning profiles (`*.mobileprovision`), or `service_role` tokens.
- Never add `NSLocationAlwaysAndWhenInUseUsageDescription`, `NSUserTrackingUsageDescription`, `NSAllowsArbitraryLoads`, or `UserDefaults` token storage.
- Preserve Swift 6 complete strict concurrency (`SWIFT_STRICT_CONCURRENCY = complete`).
- Follow [TRADEMARKS.md](./TRADEMARKS.md) and [docs/DEPENDENCY_UPGRADES.md](./docs/DEPENDENCY_UPGRADES.md).

## 3. Verification (macOS / GitHub Actions `macos-15`)
```bash
swiftlint lint --strict
(cd Packages/RhyviaKit && swift test -Xswiftc -strict-concurrency=complete)
xcodegen generate
xcodebuild test -project Rhyvia.xcodeproj -scheme Rhyvia -destination "platform=iOS Simulator,name=iPhone 16,OS=latest" CODE_SIGNING_ALLOWED=NO
```
