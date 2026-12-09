import Foundation
import Testing
@testable import RhyviaCore

@Suite("Open-Source Notices & Legal Readiness (M7.9 / Gate E1)")
struct LegalNoticesAndReadinessTests {
    @Test("Catalog includes RHYVIA Apache-2.0 NOTICE, MapLibre C++ notices, and all 10 audited SwiftPM packages")
    func catalogCompleteness() {
        let ids = Set(OpenSourceNoticesCatalog.entries.map(\.id))
        let required: Set<String> = [
            "rhyvia-apple",
            "maplibre-gl-native-distribution",
            "maplibre-native-cpp-notices",
            "supabase-swift",
            "opentelemetry-swift-core",
            "swift-asn1",
            "swift-atomics",
            "swift-clocks",
            "swift-concurrency-extras",
            "swift-crypto",
            "swift-http-types",
            "xctest-dynamic-overlay",
            "osm-openfreemap"
        ]
        #expect(required.isSubset(of: ids))
        #expect(OpenSourceNoticesCatalog.rhyviaNoticeText.contains("Apache License"))
        #expect(OpenSourceNoticesCatalog.rhyviaNoticeText.contains("Trademark & Brand Exclusion"))
    }

    @Test("Search filters notices and full verbatim license texts are available for all SPDX types")
    func searchAndLicenseTexts() {
        let maplibre = OpenSourceNoticesCatalog.search("MapLibre")
        #expect(maplibre.count == 2)
        let hasXCFramework = maplibre.contains {
            $0.id == "maplibre-gl-native-distribution" && $0.spdxLicense == "BSD-2-Clause"
        }
        #expect(hasXCFramework)
        #expect(maplibre.contains(where: { $0.id == "maplibre-native-cpp-notices" }))

        let apache2 = OpenSourceNoticesCatalog.licenseFullText(for: "Apache-2.0")
        #expect(apache2.contains("Apache License, Version 2.0"))
        #expect(apache2.contains("TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION"))
        #expect(apache2.contains("9. Accepting Warranty or Additional Liability."))
        #expect(apache2.contains("END OF TERMS AND CONDITIONS"))

        let mapLibreCpp = OpenSourceNoticesCatalog.licenseFullText(for: "MapLibre-Cpp-Notices")
        #expect(mapLibreCpp.contains("MapLibre Native C++ Third-Party Notices"))
        #expect(mapLibreCpp.contains("protozero"))

        #expect(OpenSourceNoticesCatalog.licenseFullText(for: "BSD-2-Clause").contains("BSD 2-Clause"))
        #expect(OpenSourceNoticesCatalog.licenseFullText(for: "MIT").contains("MIT License"))
        #expect(OpenSourceNoticesCatalog.licenseFullText(for: "ODbL-1.0").contains("OpenStreetMap"))
    }

    @Test("Resolves app marketing version from bundle value with 0.1.0 fallback")
    func appVersionResolution() {
        #expect(RhyviaAppVersion.fallbackMarketingVersion == "0.1.0")
        #expect(RhyviaAppVersion.resolve(infoDictionaryValue: "0.1.0") == "0.1.0")
        #expect(RhyviaAppVersion.resolve(infoDictionaryValue: "1.2.3") == "1.2.3")
        #expect(RhyviaAppVersion.resolve(infoDictionaryValue: nil) == "0.1.0")
        #expect(RhyviaAppVersion.resolve(infoDictionaryValue: "   ") == "0.1.0")
        #expect(RhyviaAppVersion.resolve(infoDictionaryValue: "$(MARKETING_VERSION)") == "0.1.0")
    }

    @Test("DeepLinkValidator.parse(url:) validates canonical & staging Universal Links and rejects unsafe URLs")
    func universalLinkParsing() throws {
        let venueURL = try #require(URL(string: "https://rhyvia.fishu.io.vn/venues/round1-shibuya"))
        #expect(DeepLinkValidator.parse(url: venueURL) == .venueDetail(slug: "round1-shibuya"))

        let stagingVenueURL = try #require(URL(string: "https://rhyvia-staging.vercel.app/venues/aeon-3f"))
        #expect(DeepLinkValidator.parse(url: stagingVenueURL) == .venueDetail(slug: "aeon-3f"))

        let songsURL = try #require(URL(string: "https://rhyvia.fishu.io.vn/songs"))
        #expect(DeepLinkValidator.parse(url: songsURL) == .songs)

        let threadID = "11111111-1111-4111-8111-111111111111"
        let postID = "22222222-2222-4222-8222-222222222222"
        let forumURL = try #require(URL(string: "https://rhyvia.fishu.io.vn/forum/\(threadID)?post=\(postID)"))
        #expect(DeepLinkValidator.parse(url: forumURL) == .forumThread(threadID: threadID, postID: postID))

        let profileURL = try #require(URL(string: "https://rhyvia-staging.vercel.app/profile?tab=contributions"))
        #expect(DeepLinkValidator.parse(url: profileURL) == .profile(tab: "contributions"))

        let rejectedSamples = [
            "https://evil.example/venues/round1-shibuya",
            "https://rhyvia.app/venues/round1-shibuya",
            "http://rhyvia.fishu.io.vn/venues/round1-shibuya",
            "https://rhyvia.fishu.io.vn/venues/../admin",
            "https://rhyvia.fishu.io.vn/venues/%2e%2e/admin",
            "https://rhyvia.fishu.io.vn/venues/a%2fb",
            "https://user:pass@rhyvia.fishu.io.vn/profile",
            "https://rhyvia.fishu.io.vn:8443/songs",
            "https://rhyvia.fishu.io.vn/auth/callback?code=abc",
            "https://rhyvia.fishu.io.vn/forum/not-a-uuid",
            "https://rhyvia.fishu.io.vn/profile?tab=admin",
            "javascript:alert(1)"
        ]
        for raw in rejectedSamples {
            let candidate = try #require(URL(string: raw))
            #expect(DeepLinkValidator.parse(url: candidate) == nil)
        }
    }

    @Test("PushEnvironment maps sandbox to Apple development entitlement and honors explicit config")
    func pushEnvironmentEntitlementMapping() {
        #expect(PushEnvironment.sandbox.appleEntitlementValue == "development")
        #expect(PushEnvironment.production.appleEntitlementValue == "production")
        #expect(PushEnvironment.resolve(configuredValue: "sandbox", fallback: .production) == .sandbox)
        #expect(PushEnvironment.resolve(configuredValue: "development", fallback: .production) == .sandbox)
        #expect(PushEnvironment.resolve(configuredValue: "production", fallback: .sandbox) == .production)
        #expect(PushEnvironment.resolve(configuredValue: "$(RHYVIA_APNS_ENVIRONMENT)", fallback: .sandbox) == .sandbox)
        #expect(PushEnvironment.resolve(configuredValue: nil, fallback: .production) == .production)
    }
}
