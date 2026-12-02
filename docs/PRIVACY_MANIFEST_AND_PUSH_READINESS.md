# Apple Privacy Manifest Review & Push Notification Entitlement Guide (`M7.9`)

## 1. `Rhyvia/PrivacyInfo.xcprivacy` Audit Summary

Audited against actual M1–M6 Swift source code (`Packages/RhyviaKit/Sources/**` and `Rhyvia/**`):

| Key / Data Type | Declared | Linked to User | Tracking | Purpose | Evidence in Codebase |
| :--- | :---: | :---: | :---: | :--- | :--- |
| `NSPrivacyTracking` | `false` | — | `false` | — | Zero ad/tracking SDKs; zero ATT/IDFA usage. |
| `NSPrivacyCollectedDataTypeEmailAddress` | Yes | `true` | `false` | `AppFunctionality` | Supabase Auth email sign-in & account recovery. |
| `NSPrivacyCollectedDataTypeUserID` | Yes | `true` | `false` | `AppFunctionality` | Supabase Auth UUID + `profiles.id` attribution. |
| `NSPrivacyCollectedDataTypePreciseLocation` | Yes | `false` | `false` | `AppFunctionality` | One-shot foreground `CLLocationManager` query to `/api/venues/nearby`; never persisted. |
| `NSPrivacyCollectedDataTypeOtherUserContent` | **Added in M7.9** | `true` | `false` | `AppFunctionality` | Forum threads/replies, problem reports, venue change requests, abuse flags, profile bio (`M4`–`M6`). |
| `NSPrivacyCollectedDataTypePhotosorVideos` | **Added in M7.9** | `true` | `false` | `AppFunctionality` | Optional user-selected venue photo / problem-report media uploads (`venue-media`, `report-media`). |
| `NSPrivacyCollectedDataTypeDeviceID` | **Added in M7.9** | `true` | `false` | `AppFunctionality` | Hashed `device_id_hash` and APNs token metadata sent to `register_push_token` RPC (`M4`). |
| `NSPrivacyAccessedAPICategoryUserDefaults` (`CA92.1`) | Yes | — | — | App-only prefs | No tokens or PII written to `UserDefaults`; auth/push state stays in Keychain (`ThisDeviceOnly`). |

- **Analytics / Crash Reporting:** None declared and none collected (zero third-party crash-reporting or analytics SDKs — see backend ADR `0007-crash-reporting-posture.md`).
- **Required-Reason API Scan:** Scanned all Swift sources for `FileTimestamp`, `SystemBootTime`, `DiskSpace`, `ActiveKeyboards`, and `UserDefaults`. Zero first-party calls to file-timestamp, disk-space, boot-time, or active-keyboard APIs exist.

### Unresolved App Store Submission Questions
1. **Merged Third-Party Privacy Report:** When generating an Xcode Archive on macOS (`Product -> Archive -> Generate Privacy Report`), verify the consolidated privacy manifests bundled inside `MapLibre.xcframework` (`7.0.0`) and `supabase-swift` (`2.55.8`) + transitive Apple/Point-Free packages to confirm whether any dependency adds additional Required-Reason API categories.
2. **App Store Connect Privacy Nutrition Questionnaire:** Align manual App Store Connect Privacy answers with `PrivacyInfo.xcprivacy` and final reviewed `/privacy` policy before submission.

---

## 2. APNs Push Entitlement & Provisioning Procedure (Deferred — Not Yet Enabled)

> **Current Status:** `Rhyvia/Rhyvia.entitlements` intentionally does **NOT** include `aps-environment`. Do **not** fabricate an entitlement or claim live APNs delivery before a separately approved push-provisioning milestone.

Exact steps required when live APNs delivery is separately approved:

1. **Apple Developer Portal (Team Admin):**
   - Register explicit App IDs: `app.rhyvia.apple.staging` (staging) and `app.rhyvia.apple` (production).
   - Enable **Push Notifications** and **Associated Domains** capabilities on both App IDs.
   - Generate an **Apple Push Notifications service (APNs)** `.p8` key (`APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY_P8`).
   - Create matching Development/Ad-Hoc/App Store Distribution provisioning profiles that authorize `aps-environment`.
2. **Entitlements Update (`Rhyvia/Rhyvia.entitlements`):**
   - Add `<key>aps-environment</key><string>$(RHYVIA_APNS_ENVIRONMENT)</string>` (resolves to `development` / `sandbox` for Debug/Staging and `production` for Release, matching the provisioning profile).
3. **Backend Gate B Secret Provisioning:**
   - Configure `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY_P8`, and `APNS_BUNDLE_ID` in Supabase Edge Function secrets for the target environment only after separate Gate B approval, and disable `PUSH_DRY_RUN` only after sandbox verification succeeds.
4. **Physical-Device Verification:**
   - Verify `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)` receives a real hex APNs token on physical iPhone/iPad hardware (APNs registration is unsupported on iOS Simulator without remote push entitlement), registers via `register_push_token`, and routes cold/warm notification taps cleanly.
