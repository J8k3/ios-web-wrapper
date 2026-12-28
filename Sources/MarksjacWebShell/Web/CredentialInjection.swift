import Foundation

/// How a device's web page receives the credential the person entered in the app.
public enum CredentialInjection: Decodable, Equatable {
    /// Write the credential into the page's `localStorage` under `key` before the
    /// page's own scripts run, only when the page is on the device's origin.
    case localStorage(key: String)
    /// Send the credential as a header on the first page request only. Use this
    /// when the device's HTML itself requires authentication; the page's own
    /// later requests must carry the credential themselves.
    case header
    case none

    private enum CodingKeys: String, CodingKey { case kind, key }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "localStorage":
            let key = try container.decode(String.self, forKey: .key)
            guard !key.isEmpty else {
                throw DecodingError.dataCorruptedError(forKey: .key, in: container, debugDescription: "key is empty")
            }
            self = .localStorage(key: key)
        case "header":
            self = .header
        case "none":
            self = .none
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "unknown injection kind '\(other)'")
        }
    }
}

public enum UserScriptBuilder {
    /// Builds a document-start script that stores `value` in `localStorage[key]`,
    /// but only if the page's origin is exactly `origin`. Every value is
    /// JSON-encoded, so nothing in the token or key can break out of its string.
    public static func localStorageWrite(key: String, value: String, origin: WebOrigin) -> String {
        """
        (function () {
          try {
            if (window.top !== window.self) { return; }
            if (window.location.origin !== \(jsString(origin.serialized))) { return; }
            window.localStorage.setItem(\(jsString(key)), \(jsString(value)));
          } catch (e) {}
        })();
        """
    }

    /// A JavaScript string literal for `value`.
    public static func jsString(_ value: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])) ?? Data("\"\"".utf8)
        let encoded = String(decoding: data, as: UTF8.self)
        // JSON allows these two characters raw; older JavaScript parsers did not.
        return encoded
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
