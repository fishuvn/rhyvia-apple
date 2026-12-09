import Foundation
import Testing
@testable import RhyviaNetworking

@Suite("Environment Legal URLs & Support Hygiene (M7.9)")
struct EnvironmentAndReadinessTests {
    @Test("Environment builds legal URLs from active origin and rejects placeholder support contacts")
    func legalUrlsAndSupportHygiene() {
        let staging = RhyviaEnvironment(
            name: "staging",
            webOrigin: "https://rhyvia-staging.vercel.app",
            supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
            supabaseAnonKey: "anon",
            oauthCallbackScheme: "rhyvia-staging",
            supportURL: "http://insecure.example.com",
            supportEmail: "support@example.com"
        )
        #expect(staging.privacyPolicyURL?.absoluteString == "https://rhyvia-staging.vercel.app/privacy")
        #expect(staging.termsOfServiceURL?.absoluteString == "https://rhyvia-staging.vercel.app/terms")
        #expect(staging.accountDeletionURL?.absoluteString == "https://rhyvia-staging.vercel.app/account/delete")
        #expect(!staging.hasConfiguredSupport)

        let configured = RhyviaEnvironment(
            name: "prod",
            webOrigin: "https://rhyvia.fishu.io.vn",
            supabaseURL: "https://prod.supabase.co",
            supabaseAnonKey: "anon",
            oauthCallbackScheme: "rhyvia",
            supportURL: "https://help.rhyvia.org/support",
            supportEmail: "help@rhyvia.org"
        )
        #expect(configured.hasConfiguredSupport)
        #expect(configured.validatedSupportURL?.absoluteString == "https://help.rhyvia.org/support")
        #expect(configured.validatedSupportEmail == "help@rhyvia.org")
    }

    @Test("APNs availability requires explicit push entitlement flag and honors Staging sandbox override")
    func apnsEnvironmentAndEntitlementGate() {
        let stagingUnentitled = RhyviaEnvironment(
            name: "staging",
            webOrigin: "https://rhyvia-staging.vercel.app",
            supabaseURL: "https://dfngybicrsbgbdwcefin.supabase.co",
            supabaseAnonKey: "anon",
            oauthCallbackScheme: "rhyvia-staging",
            apnsEnvironment: .sandbox,
            isPushEntitled: false
        )
        #expect(stagingUnentitled.isSupabaseConfigured)
        #expect(!stagingUnentitled.isAPNsRegistrationAvailable)
        #expect(stagingUnentitled.resolvedPushEnvironment(fallback: .production) == .sandbox)

        let prodEntitled = RhyviaEnvironment(
            name: "prod",
            webOrigin: "https://rhyvia.fishu.io.vn",
            supabaseURL: "https://prod.supabase.co",
            supabaseAnonKey: "anon",
            oauthCallbackScheme: "rhyvia",
            apnsEnvironment: .production,
            isPushEntitled: true
        )
        #expect(prodEntitled.isAPNsRegistrationAvailable)
        #expect(prodEntitled.resolvedPushEnvironment(fallback: .sandbox) == .production)

        #expect(RhyviaEnvironment.parseBooleanFlag("YES"))
        #expect(RhyviaEnvironment.parseBooleanFlag("true"))
        #expect(RhyviaEnvironment.parseBooleanFlag("1"))
        #expect(RhyviaEnvironment.parseBooleanFlag(true))
        #expect(!RhyviaEnvironment.parseBooleanFlag("NO"))
        #expect(!RhyviaEnvironment.parseBooleanFlag("false"))
        #expect(!RhyviaEnvironment.parseBooleanFlag(nil))
    }
}
