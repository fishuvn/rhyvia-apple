import Foundation

public struct OpenSourceNotice: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let packageIdentity: String
    public let version: String
    public let spdxLicense: String
    public let relationship: String
    public let sourceURL: String
    public let notes: String

    public init(
        id: String,
        name: String,
        packageIdentity: String,
        version: String,
        spdxLicense: String,
        relationship: String,
        sourceURL: String,
        notes: String
    ) {
        self.id = id
        self.name = name
        self.packageIdentity = packageIdentity
        self.version = version
        self.spdxLicense = spdxLicense
        self.relationship = relationship
        self.sourceURL = sourceURL
        self.notes = notes
    }
}

/// Verified open-source license catalog for RHYVIA Apple.
/// Mirrors the Xcode 16.4 macOS-15 `Package.resolved` v3 audit in `THIRD_PARTY_NOTICES.md`
/// (10 resolved SwiftPM packages: 2 direct + 8 transitive), plus RHYVIA Apple Apache-2.0
/// and OpenStreetMap ODbL-1.0 map data attribution.
public enum OpenSourceNoticesCatalog {
    public static let rhyviaAppleRepoURL = "https://github.com/fishuvn/rhyvia-apple"

    public static let rhyviaNoticeText = """
    RHYVIA Apple (rhyvia-apple)
    Copyright (c) 2026 Pham Minh Duc (GitHub: fishuvn)

    This product includes software developed for the RHYVIA project (https://rhyvia.app).
    RHYVIA's original source code in this repository is licensed under the Apache License,
    Version 2.0 (Apache-2.0).

    Trademark & Brand Exclusion:
    Pursuant to Section 6 of the Apache License, Version 2.0, this license does NOT grant
    permission to use the trade names, trademarks, service marks, logos, app icons, or
    product names of RHYVIA.

    Third-Party Components:
    Third-party Swift packages (including MapLibre Native iOS and supabase-swift), Apple
    system SDKs, fonts, and map tile datasets retain their own licenses and copyrights.
    """

    public static let entries: [OpenSourceNotice] = [
        OpenSourceNotice(
            id: "rhyvia-apple",
            name: "RHYVIA Apple",
            packageIdentity: "app.rhyvia.apple",
            version: "0.1.0",
            spdxLicense: "Apache-2.0",
            relationship: "First-party",
            sourceURL: rhyviaAppleRepoURL,
            notes: "Original RHYVIA iOS/iPadOS client source code (excludes RHYVIA trademarks)."
        ),
        OpenSourceNotice(
            id: "maplibre-gl-native-distribution",
            name: "MapLibre Native iOS",
            packageIdentity: "maplibre-gl-native-distribution",
            version: "7.0.0 (rev c2e6e6bd)",
            spdxLicense: "BSD-2-Clause",
            relationship: "Direct SwiftPM XCFramework",
            sourceURL: "https://github.com/maplibre/maplibre-gl-native-distribution",
            notes: "Vector map rendering XCFramework; preserves bundled upstream C++ third-party notices."
        ),
        OpenSourceNotice(
            id: "maplibre-native-cpp-notices",
            name: "MapLibre Native C++ Third-Party Notices",
            packageIdentity: "maplibre-native-cpp-third-party",
            version: "7.0.0",
            spdxLicense: "MapLibre-Cpp-Notices",
            relationship: "Bundled C++ dependencies (inside MapLibre.xcframework)",
            sourceURL: "https://github.com/maplibre/maplibre-native/blob/main/LICENSE.md",
            notes: "Bundled permissive C/C++ notices (earcut, protozero, vtzero, RapidJSON, ICU, zlib, sqlite3)."
        ),
        OpenSourceNotice(
            id: "supabase-swift",
            name: "Supabase Swift SDK",
            packageIdentity: "supabase-swift",
            version: "2.55.8 (rev b6940fd0)",
            spdxLicense: "MIT",
            relationship: "Direct SwiftPM",
            sourceURL: "https://github.com/supabase/supabase-swift",
            notes: "Supabase Auth, PostgREST, and Storage client SDK."
        ),
        OpenSourceNotice(
            id: "opentelemetry-swift-core",
            name: "OpenTelemetry Swift Core",
            packageIdentity: "opentelemetry-swift-core",
            version: "2.6.0 (rev c6fcee77)",
            spdxLicense: "Apache-2.0",
            relationship: "Transitive (via supabase-swift)",
            sourceURL: "https://github.com/open-telemetry/opentelemetry-swift-core",
            notes: "Transitive dependency of supabase-swift; no telemetry exporter is enabled by RHYVIA."
        ),
        OpenSourceNotice(
            id: "swift-asn1",
            name: "Swift ASN.1",
            packageIdentity: "swift-asn1",
            version: "1.7.5 (rev 97fd5743)",
            spdxLicense: "Apache-2.0",
            relationship: "Transitive (via swift-crypto)",
            sourceURL: "https://github.com/apple/swift-asn1",
            notes: "ASN.1 encoding/decoding support used by swift-crypto."
        ),
        OpenSourceNotice(
            id: "swift-atomics",
            name: "Swift Atomics",
            packageIdentity: "swift-atomics",
            version: "1.3.1 (rev 0442cb5a)",
            spdxLicense: "Apache-2.0",
            relationship: "Transitive (via opentelemetry-swift-core)",
            sourceURL: "https://github.com/apple/swift-atomics",
            notes: "Low-level atomic primitives."
        ),
        OpenSourceNotice(
            id: "swift-clocks",
            name: "Swift Clocks",
            packageIdentity: "swift-clocks",
            version: "1.1.1 (rev 82440fa0)",
            spdxLicense: "MIT",
            relationship: "Transitive (via supabase-swift)",
            sourceURL: "https://github.com/pointfreeco/swift-clocks",
            notes: "Structured concurrency clock utilities."
        ),
        OpenSourceNotice(
            id: "swift-concurrency-extras",
            name: "Swift Concurrency Extras",
            packageIdentity: "swift-concurrency-extras",
            version: "1.4.3 (rev 8a4260f7)",
            spdxLicense: "MIT",
            relationship: "Transitive (via supabase-swift)",
            sourceURL: "https://github.com/pointfreeco/swift-concurrency-extras",
            notes: "Concurrency helpers used by supabase-swift."
        ),
        OpenSourceNotice(
            id: "swift-crypto",
            name: "Swift Crypto",
            packageIdentity: "swift-crypto",
            version: "4.5.2 (rev da9d28d6)",
            spdxLicense: "Apache-2.0",
            relationship: "Transitive (via supabase-swift)",
            sourceURL: "https://github.com/apple/swift-crypto",
            notes: "Cross-platform cryptographic primitives."
        ),
        OpenSourceNotice(
            id: "swift-http-types",
            name: "Swift HTTP Types",
            packageIdentity: "swift-http-types",
            version: "1.8.0 (rev bff4b690)",
            spdxLicense: "Apache-2.0",
            relationship: "Transitive (via supabase-swift)",
            sourceURL: "https://github.com/apple/swift-http-types",
            notes: "Standard Swift HTTP value types."
        ),
        OpenSourceNotice(
            id: "xctest-dynamic-overlay",
            name: "XCTest Dynamic Overlay",
            packageIdentity: "xctest-dynamic-overlay",
            version: "1.13.1 (rev d9308ad6)",
            spdxLicense: "MIT",
            relationship: "Transitive (via swift-clocks)",
            sourceURL: "https://github.com/pointfreeco/xctest-dynamic-overlay",
            notes: "Runtime issue-reporting overlay used by swift-clocks."
        ),
        OpenSourceNotice(
            id: "osm-openfreemap",
            name: "OpenStreetMap Data & OpenFreeMap Tiles",
            packageIdentity: "tiles.openfreemap.org",
            version: "Live vector tiles",
            spdxLicense: "ODbL-1.0",
            relationship: "External map data",
            sourceURL: "https://www.openstreetmap.org/copyright",
            notes: "Map data © OpenStreetMap contributors, Open Database License 1.0 (ODbL-1.0)."
        )
    ]

    public static func search(_ query: String) -> [OpenSourceNotice] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return entries }
        return entries.filter { item in
            item.name.lowercased().contains(needle) ||
                item.packageIdentity.lowercased().contains(needle) ||
                item.spdxLicense.lowercased().contains(needle) ||
                item.notes.lowercased().contains(needle)
        }
    }

    public static func licenseFullText(for spdxLicense: String) -> String {
        switch spdxLicense {
        case "Apache-2.0":
            return VerbatimLicenseTexts.apache2
        case "BSD-2-Clause":
            return LicenseFullTexts.bsd2Clause
        case "MapLibre-Cpp-Notices":
            return VerbatimLicenseTexts.mapLibreCppNotices
        case "MIT":
            return LicenseFullTexts.mit
        case "ODbL-1.0":
            return LicenseFullTexts.odbl
        default:
            return "Refer to the upstream repository for complete license terms."
        }
    }
}

private enum LicenseFullTexts {
    static let bsd2Clause = """
    BSD 2-Clause "Simplified" License

    Redistribution and use in source and binary forms, with or without modification, are
    permitted provided that the following conditions are met:
    1. Redistributions of source code must retain the above copyright notice, this list of
       conditions and the following disclaimer.
    2. Redistributions in binary form must reproduce the above copyright notice, this list
       of conditions and the following disclaimer in the documentation and/or other materials
       provided with the distribution.

    THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY
    EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF
    MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED.
    """

    static let mit = """
    MIT License

    Permission is hereby granted, free of charge, to any person obtaining a copy of this
    software and associated documentation files (the "Software"), to deal in the Software
    without restriction, including without limitation the rights to use, copy, modify,
    merge, publish, distribute, sublicense, and/or sell copies of the Software, subject to
    retaining the copyright and permission notice in all copies or substantial portions.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED.
    """

    static let odbl = """
    Open Database License (ODbL) v1.0
    https://opendatacommons.org/licenses/odbl/1-0/

    Map data is © OpenStreetMap contributors and available under ODbL 1.0.
    Vector tiles are served via OpenFreeMap. Attribution: https://www.openstreetmap.org/copyright.
    """
}
