import Testing
@testable import RhyviaCore

@Suite("Open-Source Notices & Legal Readiness (M7.9)")
struct LegalNoticesAndReadinessTests {
    @Test("Catalog includes RHYVIA Apache-2.0 NOTICE and all 10 audited SwiftPM packages")
    func catalogCompleteness() {
        let ids = Set(OpenSourceNoticesCatalog.entries.map(\.id))
        let required: Set<String> = [
            "rhyvia-apple",
            "maplibre-gl-native-distribution",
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

    @Test("Search filters notices and full license texts are available for all SPDX types")
    func searchAndLicenseTexts() {
        let maplibre = OpenSourceNoticesCatalog.search("MapLibre")
        #expect(maplibre.count == 1)
        #expect(maplibre.first?.spdxLicense == "BSD-2-Clause")

        #expect(OpenSourceNoticesCatalog.licenseFullText(for: "Apache-2.0").contains("Apache License, Version 2.0"))
        #expect(OpenSourceNoticesCatalog.licenseFullText(for: "BSD-2-Clause").contains("BSD 2-Clause"))
        #expect(OpenSourceNoticesCatalog.licenseFullText(for: "MIT").contains("MIT License"))
        #expect(OpenSourceNoticesCatalog.licenseFullText(for: "ODbL-1.0").contains("OpenStreetMap"))
    }
}
