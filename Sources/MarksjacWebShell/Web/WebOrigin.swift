import Foundation

/// A web origin (scheme, host, port), compared the way a browser compares them.
public struct WebOrigin: Equatable, Hashable, CustomStringConvertible {
    public let scheme: String
    public let host: String
    public let port: Int

    public init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        self.scheme = scheme
        self.host = host
        self.port = url.port ?? (scheme == "https" ? 443 : 80)
    }

    /// The origin as `window.location.origin` reports it: default ports omitted,
    /// IPv6 hosts in brackets.
    public var serialized: String {
        let hostPart = host.contains(":") ? "[\(host)]" : host
        let isDefaultPort = (scheme == "http" && port == 80) || (scheme == "https" && port == 443)
        return isDefaultPort ? "\(scheme)://\(hostPart)" : "\(scheme)://\(hostPart):\(port)"
    }

    public var description: String { serialized }

    public func contains(_ url: URL) -> Bool {
        WebOrigin(url: url) == self
    }
}

/// An entry in a website's allowed-host list: `example.com` matches only that
/// host; `.example.com` matches any subdomain of it (but not `example.com`).
public struct HostRule: Equatable {
    public let pattern: String

    public init?(_ pattern: String) {
        let lowered = pattern.lowercased()
        let body = lowered.hasPrefix(".") ? String(lowered.dropFirst()) : lowered
        guard HostName.isValid(body), !body.isEmpty, body.contains(".") || body == "localhost" else { return nil }
        self.pattern = lowered
    }

    public func matches(host: String) -> Bool {
        let host = host.lowercased()
        if pattern.hasPrefix(".") {
            return host.hasSuffix(pattern) && host.count > pattern.count
        }
        return host == pattern
    }
}

/// Checks host names typed by a person or received from the network before they
/// are put into a URL.
public enum HostName {
    public static func isValid(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253 else { return false }
        if isIPv6(host) { return true }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.allSatisfy { label in
            !label.isEmpty && label.count <= 63
                && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    static func isIPv6(_ host: String) -> Bool {
        host.contains(":") && host.allSatisfy { $0.isHexDigit || $0 == ":" || $0 == "." }
    }
}
