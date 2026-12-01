import SwiftUI
import RhyviaAppShell
import RhyviaAuth
import RhyviaNetworking

@main
struct RhyviaApp: App {
    private let environment: RhyviaEnvironment

    init() {
        let bundle = Bundle.main
        self.environment = RhyviaEnvironment(
            name: (bundle.object(forInfoDictionaryKey: "RhyviaEnvironmentName") as? String) ?? "dev",
            webOrigin: (bundle.object(forInfoDictionaryKey: "RhyviaWebOrigin") as? String) ?? "https://rhyvia.app",
            supabaseURL: (bundle.object(forInfoDictionaryKey: "RhyviaSupabaseURL") as? String) ?? "",
            supabaseAnonKey: (bundle.object(forInfoDictionaryKey: "RhyviaSupabaseAnonKey") as? String) ?? "",
            oauthCallbackScheme: (bundle.object(forInfoDictionaryKey: "RhyviaOAuthScheme") as? String) ?? "rhyvia"
        )
    }

    var body: some Scene {
        WindowGroup {
            AdaptiveRootView(environment: environment) { props in
                RhyviaMapLibreView(props: props)
            }
            .onOpenURL { url in
                _ = AuthCallbackParser.parse(url)
            }
        }
    }
}
