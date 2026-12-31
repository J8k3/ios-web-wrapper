import SwiftUI

/// Shows one public website, full screen.
///
/// ```json
/// "start": { "plugin": "website", "settings": {
///     "url": "https://example.com/",
///     "allowedHosts": ["example.com", ".example.com"],
///     "persistWebsiteData": true,
///     "accessCookie": { "name": "app_key", "valueInfoKey": "SiteAccessKey" }  // optional
/// } }
/// ```
public enum WebsitePlugin: ShellPlugin {
    public static let id = "website"

    public struct Settings: Decodable {
        public let url: URL
        /// Hosts the app may navigate to; everything else opens in Safari.
        /// Defaults to the host of `url`.
        public let allowedHosts: [String]?
        /// Keep cookies/storage between launches (needed for sites with sign-in).
        public let persistWebsiteData: Bool?
        public let pullToRefresh: Bool?
        /// For a site that only answers this app: the cookie it checks for.
        let accessCookie: AccessCookie?
    }

    @MainActor
    public static func makeRootView(context: ShellContext) throws -> AnyView {
        let settings = try context.settings(as: Settings.self)
        let policy = try validate(settings)
        let cookies = try settings.accessCookie.map { access in
            [try access.cookie(value: Bundle.main.object(forInfoDictionaryKey: access.valueInfoKey) as? String, for: settings.url)]
        } ?? []
        let configuration = WebContentConfiguration(
            initialRequest: URLRequest(url: settings.url, timeoutInterval: 20),
            policy: policy,
            cookies: cookies,
            persistsWebsiteData: settings.persistWebsiteData ?? true,
            trust: .system,
            allowsPullToRefresh: settings.pullToRefresh ?? true)
        return AnyView(WebsiteRootView(configuration: configuration))
    }

    /// Checks the settings and returns where the app may navigate.
    @discardableResult
    public static func validate(_ settings: Settings) throws -> NavigationPolicy {
        guard settings.url.scheme?.lowercased() == "https", let host = settings.url.host else {
            throw ShellConfigurationError.invalid("start.settings.url must be an https URL")
        }
        let patterns = settings.allowedHosts ?? [host]
        let rules = try patterns.map { pattern -> HostRule in
            guard let rule = HostRule(pattern) else {
                throw ShellConfigurationError.invalid("start.settings.allowedHosts entry '\(pattern)' is not a host name")
            }
            return rule
        }
        let policy = NavigationPolicy(scope: .hosts(rules))
        guard policy.isInScope(settings.url) else {
            throw ShellConfigurationError.invalid("start.settings.url is not covered by allowedHosts")
        }
        return policy
    }
}

struct WebsiteRootView: View {
    let configuration: WebContentConfiguration
    @StateObject private var controller = WebViewController()
    @Environment(\.shellTheme) private var theme

    var body: some View {
        WebScreen(configuration: configuration, controller: controller)
            // The page scrolls behind the home indicator; the web view insets its content for it.
            .ignoresSafeArea(.container, edges: .bottom)
            .background((theme?.background ?? .clear).ignoresSafeArea())
            .overlay {
                // Continues the launch screen until the first page is ready.
                if let theme, !controller.hasLoaded, controller.failure == nil {
                    BrandCover(theme: theme)
                        .overlay(alignment: .bottom) { ProgressView().tint(theme.primary).padding(48) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Loading \(theme.branding.displayName)")
                }
            }
    }
}
