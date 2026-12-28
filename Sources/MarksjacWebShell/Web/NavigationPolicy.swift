import Foundation

public enum NavigationDecision: Equatable {
    case allow
    case openExternally
    case cancel
}

/// Decides where the web view may go. Anything outside the app's scope either
/// opens in the system browser (when the person tapped a link) or is blocked,
/// so a page can never steer the app's web view, and the credentials injected
/// into it, to a host the app wasn't built for.
public struct NavigationPolicy: Equatable {
    public enum Scope: Equatable {
        /// Exactly one origin: a device's local web server.
        case origin(WebOrigin)
        /// A public website: https hosts matching any rule.
        case hosts([HostRule])
    }

    public let scope: Scope

    public init(scope: Scope) {
        self.scope = scope
    }

    static let externalSchemes: Set<String> = ["mailto", "tel", "sms", "facetime", "maps", "itms-apps"]

    public func isInScope(_ url: URL) -> Bool {
        switch scope {
        case .origin(let origin):
            return origin.contains(url)
        case .hosts(let rules):
            guard url.scheme?.lowercased() == "https", let host = url.host else { return false }
            return rules.contains { $0.matches(host: host) }
        }
    }

    public func decide(url: URL?, isMainFrame: Bool, isUserInitiated: Bool) -> NavigationDecision {
        guard let url, let scheme = url.scheme?.lowercased() else { return .cancel }

        if scheme == "about" {
            let target = url.absoluteString.lowercased()
            return target == "about:blank" || target == "about:srcdoc" ? .allow : .cancel
        }

        if isInScope(url) { return .allow }

        if !isMainFrame {
            // Embedded frames (maps, video players) are isolated by origin and
            // never receive the app's injected scripts, which are main-frame only.
            return scheme == "https" ? .allow : .cancel
        }

        if (scheme == "https" || scheme == "http" || Self.externalSchemes.contains(scheme)) && isUserInitiated {
            return .openExternally
        }
        return .cancel
    }
}
