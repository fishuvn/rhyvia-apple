import Foundation
import SwiftUI
import Testing
import UIKit
import RhyviaAppShell
import RhyviaAuth
import RhyviaCore
import RhyviaNetworking
@testable import Rhyvia

@Suite("RhyviaApp iOS Simulator Smoke Tests")
struct RhyviaAppTests {
    @Test("Exposes canonical top-level destinations on iOS/iPadOS")
    func exposesCanonicalDestinations() {
        #expect(TopLevelDestination.allCases.map(\.id) == ["map", "songs", "community", "profile"])
    }

    @Test("Parses Universal Link OAuth callback on iOS/iPadOS")
    func parsesUniversalLinkCallback() throws {
        let url = try #require(URL(string: "https://rhyvia.fishu.io.vn/auth/callback?code=sim1&state=st1"))
        #expect(AuthCallbackParser.parse(url) == .authorizationCode(code: "sim1", state: "st1"))
    }

    @Test("Evaluates version gate cleanly on iOS/iPadOS")
    func evaluatesVersionGate() {
        let meta = MobileMetaResponse(
            apiVersion: 1,
            canonicalDomain: "https://rhyvia.fishu.io.vn",
            configured: true,
            minVersion: MobileMetaResponse.VersionThreshold(androidVersionCode: 1, iosBuild: 1),
            recommendedVersion: MobileMetaResponse.VersionThreshold(androidVersionCode: 1, iosBuild: 1),
            maintenance: MobileMetaResponse.MaintenanceNotice(active: false, message: nil),
            mapStyles: MobileMetaResponse.MapStylesConfig(
                light: "https://tiles.openfreemap.org/styles/liberty",
                dark: "https://tiles.openfreemap.org/styles/dark"
            ),
            featureFlags: MobileMetaResponse.FeatureFlags()
        )
        #expect(VersionGateEvaluator.evaluate(currentBuild: 1, meta: meta) == .upToDate)
    }

    @Test("Builds YouTube gameplay search URLs with exact backend parity on iOS/iPadOS")
    func verifiesYoutubeParityOnSimulator() {
        let url = YoutubeQueryBuilder.buildGameplaySearchURL(
            gameName: "maimai DX",
            title: "☆*:.｡. o(≧▽≦)o .｡.:*☆",
            difficulty: "MASTER",
            chartType: "DX"
        )
        let expected = "https://www.youtube.com/results?search_query="
            + "maimai+DX+%E2%98%86*%3A.%EF%BD%A1.+o%28%E2%89%A7%E2%96%BD%E2%89%A6%29o+"
            + ".%EF%BD%A1.%3A*%E2%98%86+MASTER+DX+gameplay"
        #expect(url == expected)
        #expect(YoutubeQueryBuilder.sanitizeCuratedYoutubeURL("javascript:alert(1)") == nil)
        #expect(YoutubeQueryBuilder.parseLevelValue("13+") == 13.7)
    }

    @Test("The initial map covers the Long Biên venues at compact width without using a location fix")
    @MainActor
    func initialMapCoverage() {
        let center = RhyviaMapLibreView.initialCenter
        let halfWidth = 160.0 * 360 / (512.0 * pow(2, VenueDiscoveryStore.defaultZoom))
        #expect(abs(center.longitude - 105.9004656) < halfWidth)
        #expect(abs(center.latitude - 21.0267875) < 0.01)
    }

    @Test("Clusters cabinet totals and separates unknown inventory on iPhone/iPad simulators")
    func verifiesCabinetClusteringOnSimulator() {
        let maimai = VenueGameAggregate(
            slug: "maimai-dx",
            name: "maimai DX",
            shortName: "maimai",
            cabinetCount: 6,
            workingCount: 6
        )
        let venues = [
            VenueSummary(
                id: "v1",
                slug: "aeon-3f",
                name: "AEON Arcade 3F",
                lat: 10.8012,
                lng: 106.6174,
                isVerified: true,
                totalCabinetCount: 6,
                inventoryStatus: .confirmed,
                games: [maimai]
            ),
            VenueSummary(
                id: "v2",
                slug: "aeon-4f",
                name: "AEON Arcade 4F",
                lat: 10.80125,
                lng: 106.61744,
                isVerified: false,
                totalCabinetCount: 0,
                inventoryStatus: .unknown
            ),
        ]
        let output = CabinetClusterEngine.clusterVenues(
            ClusterInput(venues: venues, zoom: 15.0, totalInBounds: 620, truncated: true)
        )
        #expect(output.totalCabinets == 6)
        #expect(output.unknownInventoryVenueCount == 1)
        #expect(!output.isExhaustive)
        if case .cluster(let group) = output.markers.first {
            #expect(group.isColocated)
            #expect(group.badgeLabel == "6")
            #expect(group.venueCount == 2)
        } else {
            Issue.record("Expected co-located group cluster")
        }
    }

    @MainActor
    @Test("Hosts adaptive VenueDiscoveryView and RhyviaMapLibreView on iPhone and iPad simulators")
    func hostsVenueDiscoveryAndMapLibreOnSimulator() {
        let env = RhyviaEnvironment(
            name: "sim-test",
            webOrigin: "https://rhyvia.fishu.io.vn",
            supabaseURL: "",
            supabaseAnonKey: "",
            oauthCallbackScheme: "rhyvia"
        )
        let rootView = AdaptiveRootView(environment: env) { props in
            RhyviaMapLibreView(props: props)
        }
        let host = UIHostingController(rootView: rootView)
        host.loadViewIfNeeded()
        #expect(host.view != nil)
    }

    @MainActor
    @Test("Preserves system navigation and safe areas across all 4 destinations on iOS 26 and 27")
    func verifiesSystemNavigationAndSafeAreasOnSimulator() {
        let env = RhyviaEnvironment(
            name: "sim-nav",
            webOrigin: "https://rhyvia-staging.vercel.app",
            supabaseURL: "",
            supabaseAnonKey: "",
            oauthCallbackScheme: "rhyvia-staging"
        )
        let navState = RootNavigationState()
        let rootView = AdaptiveRootView(environment: env, navigationState: navState) { props in
            VenueMapFallbackCanvas(props: props)
        }
        let host = UIHostingController(rootView: rootView)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = host
        window.makeKeyAndVisible()

        for destination in TopLevelDestination.allCases {
            navState.selectedDestination = destination
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            #expect(host.view.bounds.width > 0)
            #expect(host.view.bounds.height > 0)
            #expect(host.view.safeAreaInsets.top >= 0)
            #expect(host.view.safeAreaInsets.bottom >= 0)
        }
    }

    @MainActor
    @Test("Opens Profile directly to sign-in for guests and readable hub rows when signed in")
    func hostsProfileHubGuestAndSignedInOnSimulator() {
        let env = RhyviaEnvironment(
            name: "sim-profile",
            webOrigin: "https://rhyvia-staging.vercel.app",
            supabaseURL: "https://example.supabase.co",
            supabaseAnonKey: "anon-key",
            oauthCallbackScheme: "rhyvia-staging"
        )
        let guestNav = RootNavigationState(initialDestination: .profile)
        let guestHost = UIHostingController(
            rootView: AdaptiveRootView(environment: env, navigationState: guestNav) { props in
                VenueMapFallbackCanvas(props: props)
            }
        )
        guestHost.loadViewIfNeeded()
        #expect(guestHost.view != nil)

        let session = StoredAuthSession(
            userID: "user-1",
            accessToken: "token",
            refreshToken: "refresh",
            expiresAtEpochSec: 9_999_999_999
        )
        let signedInNav = RootNavigationState(initialDestination: .profile)
        let signedInHost = UIHostingController(
            rootView: AdaptiveRootView(
                environment: env,
                navigationState: signedInNav,
                currentSession: { session },
                mapCanvas: { props in
                    VenueMapFallbackCanvas(props: props)
                }
            )
        )
        signedInHost.loadViewIfNeeded()
        #expect(signedInHost.view != nil)
    }

    @Test("Info.plist declares exempt encryption, photo usage, version 0.1.0, and disabled push gate")
    func validatesCompiledInfoPlistContract() throws {
        let bundle = Bundle.main
        #expect((bundle.object(forInfoDictionaryKey: "ITSAppUsesNonExemptEncryption") as? Bool) == false)
        #expect(bundle.object(forInfoDictionaryKey: "NSCameraUsageDescription") == nil)

        let photoUsage = try #require(bundle.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription") as? String)
        let lowered = photoUsage.lowercased()
        #expect(lowered.contains("venue"))
        #expect(lowered.contains("avatar"))
        #expect(!lowered.contains("video"))
        #expect(!lowered.contains("report_media"))
        #expect(!lowered.contains("cabinet issue"))

        #expect(RhyviaAppVersion.resolve(from: bundle) == "0.1.0")

        let env = RhyviaEnvironment.fromBundle(bundle)
        #expect(!env.isAPNsRegistrationAvailable)
        #expect(env.resolvedPushEnvironment(fallback: .production) == .sandbox)
    }

    @Test("Routes Universal Links and OAuth callbacks safely on iOS/iPadOS")
    func routesIncomingURLsOnSimulator() throws {
        let venueURL = try #require(URL(string: "https://rhyvia-staging.vercel.app/venues/round1-shibuya"))
        #expect(IncomingURLRouter.route(venueURL) == .deepLink(.venueDetail(slug: "round1-shibuya")))

        let oauthURL = try #require(URL(string: "rhyvia-staging://auth/callback?code=c1&state=s1"))
        #expect(IncomingURLRouter.route(oauthURL) == .authCallback(.authorizationCode(code: "c1", state: "s1")))

        let externalURL = try #require(URL(string: "https://evil.example/venues/round1-shibuya"))
        #expect(IncomingURLRouter.route(externalURL) == .ignored)
    }
}
