# Apple Privacy Manifest Review & Push Notification Entitlement Guide

## 1. `Rhyvia/PrivacyInfo.xcprivacy` & `Rhyvia/Info.plist` Audit Summary

Audited against actual Swift source code (`Packages/RhyviaKit/Sources/**` and `Rhyvia/**`):

| Key / Data Type | Declared | Linked to User | Tracking | Purpose | Evidence in Codebase |
| :--- | :---: | :---: | :---: | :--- | :--- |
| `NSPrivacyTracking` | `false` | — | `false` | — | Zero ad/tracking SDKs; zero ATT/IDFA usage. |
| `NSPrivacyCollectedDataTypeEmailAddress` | Yes | `true` | `false` | `AppFunctionality` | Supabase Auth email sign-in & account recovery. |
| `NSPrivacyCollectedDataTypeUserID` | Yes | `true` | `false` | `AppFunctionality` | Supabase Auth UUID + `profiles.id` attribution. |
| `NSPrivacyCollectedDataTypePreciseLocation` | Yes | `false` | `false` | `AppFunctionality` | One-shot foreground `CLLocationManager` query to `/api/venues/nearby`; never persisted. |
| `NSPrivacyCollectedDataTypeOtherUserContent` | Yes | `true` | `false` | `AppFunctionality` | Forum threads/replies, problem reports, venue change requests, abuse flags, profile bio. |
| `NSPrivacyCollectedDataTypePhotosorVideos` | Yes | `true` | `false` | `AppFunctionality` | Optional user-selected venue photo and profile avatar image uploads via SwiftUI `PhotosPicker` (`.images` only) + `MediaUploadStore` (videos and `report_media` are disabled in this build). |
| `NSPrivacyCollectedDataTypeDeviceID` | Yes | `true` | `false` | `AppFunctionality` | Hashed `device_id_hash` and APNs token metadata sent to `register_push_token` RPC. |
| `NSPrivacyAccessedAPICategoryUserDefaults` (`CA92.1`) | Yes | — | — | App-only prefs | No tokens or PII written to `UserDefaults`; auth/push state stays in Keychain (`ThisDeviceOnly`). |

- **Export Compliance (`ITSAppUsesNonExemptEncryption = false`)**: Declared in `Rhyvia/Info.plist` on the engineering assumption that RHYVIA uses only standard exempt Apple OS encryption (HTTPS/TLS via `URLSession`, Keychain, and `CryptoKit` SHA-256). **Requires final owner/legal compliance confirmation before App Store submission.**
- **Removed `NSCameraUsageDescription`**: Zero camera capture APIs (`AVCaptureDevice`, `UIImagePickerController`, or live capture sessions) exist in this build. Removing the unused key prevents Apple App Store Guideline 5.1.1 unused-permission rejection; re-add only if camera capture is implemented.
- **Aligned `NSPhotoLibraryUsageDescription`**: Describes only user-selected venue photos and profile avatar image uploads (no video or `report_media` claims).
- **Analytics / Crash Reporting**: None declared and none collected (zero third-party crash-reporting or analytics SDKs — see backend ADR `0007-crash-reporting-posture.md`).
- **Required-Reason API Scan**: Scanned all Swift sources for `FileTimestamp`, `SystemBootTime`, `DiskSpace`, `ActiveKeyboards`, and `UserDefaults`. Zero first-party calls to file-timestamp, disk-space, boot-time, or active-keyboard APIs exist.

### Xcode Archive Privacy Report Audit Checklist (Pre-Submission Gate E5)

Before submitting any TestFlight or App Store Connect release build on macOS with Xcode 16.4:

- [ ] Run `Product -> Archive` for `Release` (and `Staging`) and click **Generate Privacy Report** in Xcode Organizer.
- [ ] Inspect merged privacy declarations from `MapLibre.xcframework` (`7.0.0`) and `supabase-swift` (`2.55.8`) plus all 8 transitive SwiftPM packages (`opentelemetry-swift-core`, `swift-asn1`, `swift-atomics`, `swift-clocks`, `swift-concurrency-extras`, `swift-crypto`, `swift-http-types`, `xctest-dynamic-overlay`).
- [ ] Confirm zero unexpected `NSPrivacyTracking = true` flags or undisclosed `NSPrivacyAccessedAPITypes` reasons appear in the merged PDF.
- [ ] Verify 100% parity between `Rhyvia/PrivacyInfo.xcprivacy`, the generated Privacy Report, the published `/privacy` policy, and the App Store Connect Privacy Nutrition Label questionnaire.
- [ ] Confirm owner/legal sign-off on `ITSAppUsesNonExemptEncryption = false`.

---

## 2. APNs Push Entitlement & Provisioning Procedure (Deferred Until Gate E6)

> **Current Status:** `Rhyvia/Rhyvia.entitlements` intentionally does **NOT** include `aps-environment`, and `RHYVIA_PUSH_ENTITLED = NO` is set across `Config/Dev.xcconfig`, `Config/Staging.xcconfig`, and `Config/Prod.xcconfig`. Consequently `RhyviaEnvironment.isAPNsRegistrationAvailable` evaluates to `false` until Gate E6 enables signed push provisioning, preventing silent `registerForRemoteNotifications()` failures or broken permission prompts.

### Apple Entitlement vs. Backend Logical Environment Mapping

Apple's `aps-environment` entitlement ONLY accepts `"development"` or `"production"` (Apple rejects `"sandbox"` as an entitlement value). Meanwhile, RHYVIA's backend `register_push_token` RPC expects logical environment `"sandbox"` or `"production"`. Both are kept cleanly separated in `Config/*.xcconfig`:

| Build Config | `RHYVIA_APNS_ENTITLEMENT_ENV` (`aps-environment`) | `RHYVIA_APNS_ENVIRONMENT` (Backend RPC) | `RHYVIA_PUSH_ENTITLED` (Gate E6 Flag) |
| :--- | :--- | :--- | :--- |
| `Debug` (`Config/Dev.xcconfig`) | `development` | `sandbox` | `NO` (enable in Gate E6) |
| `Staging` (`Config/Staging.xcconfig`, Release config) | `development` | `sandbox` | `NO` (enable in Gate E6) |
| `Release` (`Config/Prod.xcconfig`) | `production` | `production` | `NO` (enable in Gate E6) |

`RhyviaApp` reads `RHYVIA_APNS_ENVIRONMENT` directly from `Info.plist` so **Staging** (a Release configuration where `#if DEBUG` is false) always registers tokens under `.sandbox` instead of `.production`.

### Exact Steps When Live APNs Delivery Is Approved (Gate E6)

1. **Apple Developer Portal (Team Admin):**
   - Register explicit App IDs: `app.rhyvia.apple.staging` (staging) and `app.rhyvia.apple` (production).
   - Enable **Push Notifications** and **Associated Domains** capabilities on both App IDs.
   - Generate an **Apple Push Notifications service (APNs)** `.p8` key (`APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY_P8`).
   - Create matching Development/Ad-Hoc/App Store Distribution provisioning profiles that authorize `aps-environment`.
2. **Entitlements & Build Config Update (`Rhyvia/Rhyvia.entitlements` + `Config/*.xcconfig`):**
   - Add `<key>aps-environment</key><string>$(RHYVIA_APNS_ENTITLEMENT_ENV)</string>` to `Rhyvia/Rhyvia.entitlements` (resolves strictly to `development` for Debug/Staging and `production` for Release — never `"sandbox"`).
   - Flip `RHYVIA_PUSH_ENTITLED = YES` only in signed configurations backed by a matching push-enabled provisioning profile.
3. **Backend Gate E6 Secret Provisioning:**
   - Configure `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY_P8`, and `APNS_BUNDLE_ID` in Supabase Edge Function secrets for the target environment only after separate approval, and disable `PUSH_DRY_RUN` only after sandbox verification succeeds.
4. **Physical-Device Verification:**
   - Verify `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)` receives a real hex APNs token on physical iPhone/iPad hardware (APNs registration is unsupported on unentitled simulator builds), registers via `register_push_token` with the expected `environment` (`sandbox` on Dev/Staging, `production` on Prod), and routes cold/warm notification taps cleanly.
