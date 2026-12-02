# RHYVIA Apple — Physical iPhone & iPad Runtime QA Checklist (M1–M7.9)

> **Current Execution Status:** **`NOT TESTED`** (development host is headless Debian Linux with zero macOS/Xcode or physical iPhone/iPad hardware).
> GitHub Actions CI (`macos-15`, Xcode 16.4) verifies `SwiftLint --strict`, Swift 6 strict-concurrency `RhyviaKit` package tests, and iPhone 16 / iPad Pro 13-inch Simulator smoke tests. **Simulator runs do NOT prove physical-device Metal tile rendering, GPS hardware dialogs, VoiceOver gestures, real Keychain reinstall persistence, or APNs hardware behavior.** Execute every case below on physical iPhone and iPad hardware against `https://rhyvia-staging.vercel.app` before release sign-off.

---

## 1. Build & Device Matrix

- **Device A (Physical iPhone):** iOS 17 / iOS 18 compact width (e.g. iPhone SE 3rd gen, iPhone 15, or iPhone 16).
- **Device B (Physical iPad):** iPadOS 17 / iPadOS 18 regular width supporting `NavigationSplitView`, Split View, and Stage Manager.
- **Staging Build Command (macOS with Xcode 16.4):**
  1. Set local non-committed `RHYVIA_SUPABASE_URL = https:/$()/dfngybicrsbgbdwcefin.supabase.co` and `RHYVIA_SUPABASE_ANON_KEY = <STAGING_ANON_KEY>` in `Config/Staging.xcconfig` (`RHYVIA_WEB_ORIGIN` is already `https:/$()/rhyvia-staging.vercel.app`).
  2. Run `xcodegen generate --spec project.yml && open Rhyvia.xcodeproj`, select the **Staging** scheme/configuration, and deploy to physical iPhone and iPad.

---

## 2. Device Execution Matrix (All Items Initialized `NOT TESTED`)

| ID | Area | Preconditions | Steps | Expected Result | Actual Result | Status | Device Model | iOS / iPadOS Version |
| :--- | :--- | :--- | :--- | :--- | :--- | :---: | :--- | :--- |
| `APL-01` | iPhone & iPad Launch & Adaptive Layout | Staging build installed on physical iPhone and iPad | Launch app on both devices; inspect Profile -> About; resize iPad in Split View / Stage Manager | Zero crash; shows `staging`, `https://rhyvia-staging.vercel.app`; iPhone uses compact tabs, iPad renders `NavigationSplitView` cleanly | *(record result)* | `NOT TESTED` | | |
| `APL-02` | Map Rendering, GPS & Permissions | Online; Location Services on & off | Open Map (`MLNMapView`), pan/zoom, switch Light/Dark Mode; tap Locate Me (Allow Once, Approximate, Don't Allow, Airplane Mode GPS error) | Metal vector tiles render smoothly; style switches `liberty`/`dark`; zero "Always" prompt; one-shot fix stops GPS arrow; denial leaves manual search usable | *(record result)* | `NOT TESTED` | | |
| `APL-03` | Offline Cache & Account Switching | Browse venues, songs, and forum threads online with QA user `A` | Enable Airplane Mode, force-quit, relaunch; inspect cached data; reconnect; Sign Out and sign in as QA user `B` | SwiftData offline caches render with stale banner and zero PII; background-cancel/resume stays Swift 6 safe; account switch wipes user-scoped caches | *(record result)* | `NOT TESTED` | | |
| `APL-04` | Keychain Lifecycle | Signed in with disposable QA user | Force-quit app & relaunch (confirm persistence); delete app & reinstall from Xcode (document OS Keychain persistence behavior); test Sign Out & disposable account deletion (`DELETE`) | Session persists across app termination; Sign Out and account deletion clear Keychain session tokens; iOS reinstall Keychain behavior documented explicitly | *(record result)* | `NOT TESTED` | | |
| `APL-05` | Deep Links | Staging app installed; signed in | Open `rhyvia-staging://auth/callback?code=test` via Safari/Notes; test untrusted `https://evil.example/auth/callback?code=x`; tap forum notification in Inbox | Trusted staging callback parsed; untrusted host ignored; inbox tap opens target forum thread and highlights post | *(record result)* | `NOT TESTED` | | |
| `APL-06` | VoiceOver & Dynamic Type | VoiceOver enabled; Dynamic Type set to `AX3–AX5` + Reduce Motion ON | Navigate Map markers (`?` vs `0 confirmed`), Forum, Profile, Moderation, and Profile -> About -> Open-Source Notices | All interactive controls announce clear spoken labels (never color-only); text wraps cleanly without clipping; Reduce Motion respected | *(record result)* | `NOT TESTED` | | |
| `APL-07` | Forum Markdown & Moderation | Disposable ordinary user, suspended user, and admin accounts | Render untrusted HTML/JS Markdown payloads in Forum; verify suspended user sees read-only restriction; verify admin moderation actions on iPhone and iPad | Raw HTML/JS renders strictly as inert text (zero `WKWebView` execution); ordinary user has no Moderation tab; server enforces permissions | *(record result)* | `NOT TESTED` | | |
| `APL-08` | Push Permission UI (No Live APNs Claim) | Signed in on physical iPhone/iPad (note: `aps-environment` not yet provisioned) | Open Profile -> Preferences; inspect Device Push Status and tap Enable Push Notifications (Grant and Deny flows) | OS notification prompt behaves cleanly without crash; UI accurately shows unavailable/unprovisioned APNs state without claiming live delivery | *(record result)* | `NOT TESTED` | | |
| `APL-09` | Legal, Support & Open-Source Notices | Signed out & signed in | Open Profile -> About; tap Privacy Policy, Terms, Account Deletion, RHYVIA NOTICE, and search `MapLibre` / `supabase-swift` in Open-Source Notices | Legal links target `https://rhyvia-staging.vercel.app/{privacy,terms,account/delete}`; support shows honest unconfigured notice (zero fake email); all 10 SwiftPM packages & license texts readable | *(record result)* | `NOT TESTED` | | |
| `APL-10` | Account Deletion Cleanup | Disposable QA user (`qa-del`) | In Profile -> Profile, enter wrong confirmation (`delete`), then exact `DELETE` | Wrong confirmation keeps button disabled/rejected; exact `DELETE` removes server account + clears local Keychain/caches cleanly | *(record result)* | `NOT TESTED` | | |

---

## 3. Sign-Off Record

| Field | Value |
| :--- | :--- |
| Tested Commit SHA | |
| Staging Origin Verified | `https://rhyvia-staging.vercel.app` |
| Physical iPhone Model / iOS Version | |
| Physical iPad Model / iPadOS Version | |
| Reviewer & Date | |
| Final Verdict (`PASS` / `FAIL` / `NOT TESTED`) | `NOT TESTED` |
