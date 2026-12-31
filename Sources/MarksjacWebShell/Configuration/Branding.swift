import Foundation

/// Per-app look and identity. The app icon, display name and launch screen are
/// set in each app target (they must exist before any code runs); everything the
/// shell draws itself comes from here.
public struct Branding: Codable, Equatable {
    public enum Appearance: String, Codable {
        case system, light, dark
    }

    /// Colors for dark mode, for an app whose `appearance` is `system`.
    public struct DarkColors: Codable, Equatable {
        public let primaryColor: String
        public let backgroundColor: String
        public let foregroundColor: String
    }

    public let displayName: String
    /// Buttons, links and highlights.
    public let primaryColor: String
    /// Screen backgrounds, including the privacy cover shown in the app switcher.
    public let backgroundColor: String
    /// Text on `backgroundColor`.
    public let foregroundColor: String
    /// Without these, the colors above are used in dark mode too.
    public let dark: DarkColors?
    /// Name of an image in the app's asset catalog, shown on the privacy cover.
    public let logoImage: String?
    public let appearance: Appearance?
    /// Shown as links below the app's content. The App Store requires a privacy policy inside the app.
    public let privacyPolicyURL: URL?
    public let supportURL: URL?

    func validate() throws {
        if displayName.trimmingCharacters(in: .whitespaces).isEmpty {
            throw ShellConfigurationError.invalid("branding.displayName is empty")
        }
        var colors = [("primaryColor", primaryColor), ("backgroundColor", backgroundColor), ("foregroundColor", foregroundColor)]
        if let dark {
            colors += [("dark.primaryColor", dark.primaryColor), ("dark.backgroundColor", dark.backgroundColor),
                       ("dark.foregroundColor", dark.foregroundColor)]
        }
        for (key, value) in colors {
            if RGBAColor(hex: value) == nil {
                throw ShellConfigurationError.invalid("branding.\(key) '\(value)' is not a #RRGGBB or #RRGGBBAA color")
            }
        }
        for (key, value) in [("privacyPolicyURL", privacyPolicyURL), ("supportURL", supportURL)] {
            if let url = value, url.scheme?.lowercased() != "https" {
                throw ShellConfigurationError.invalid("branding.\(key) must be an https URL")
            }
        }
    }
}

/// A color parsed from `#RRGGBB` or `#RRGGBBAA`.
public struct RGBAColor: Equatable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix("#") else { return nil }
        text.removeFirst()
        guard text.count == 6 || text.count == 8,
              text.allSatisfy(\.isHexDigit),
              let value = UInt64(text, radix: 16) else { return nil }
        let rgba = text.count == 6 ? (value << 8) | 0xFF : value
        red = Double((rgba >> 24) & 0xFF) / 255
        green = Double((rgba >> 16) & 0xFF) / 255
        blue = Double((rgba >> 8) & 0xFF) / 255
        alpha = Double(rgba & 0xFF) / 255
    }
}
