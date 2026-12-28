import Foundation

/// A cookie that proves to a website that the request comes from this app.
///
/// The value ships inside the app, so someone determined can extract it. It keeps
/// casual visitors out; it is not a secret that protects private data.
struct AccessCookie: Decodable, Equatable {
    /// The cookie's name, as the site expects it.
    let name: String
    /// The Info.plist key that holds the value. The value is filled in at build
    /// time (scripts/with-secrets.sh) and never written in shell.json.
    let valueInfoKey: String

    /// Kept short so a removed key doesn't linger; it is set again at every launch.
    static let lifetime = 30 * 24 * 60 * 60

    /// Builds a cookie limited to the exact host of `url`, https only and hidden from scripts.
    func cookie(value: String?, for url: URL) throws -> HTTPCookie {
        guard Self.isSafe(name) else {
            throw ShellConfigurationError.invalid("start.settings.accessCookie.name is not a valid cookie name")
        }
        guard let value, Self.isSafe(value) else {
            throw ShellConfigurationError.invalid("this build has no valid \(valueInfoKey); build it with scripts/with-secrets.sh or scripts/release.sh")
        }
        let header = "\(name)=\(value); Path=/; Max-Age=\(Self.lifetime); Secure; HttpOnly; SameSite=Strict"
        guard url.scheme?.lowercased() == "https",
              let cookie = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": header], for: url).first else {
            throw ShellConfigurationError.invalid("start.settings.accessCookie could not be created")
        }
        return cookie
    }

    private static func isSafe(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 1024
            && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}
