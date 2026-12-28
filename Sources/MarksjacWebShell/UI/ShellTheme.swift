import SwiftUI

/// Colors and identity derived from `Branding`, available to every shell view.
public struct ShellTheme {
    public let branding: Branding
    public let primary: Color
    public let background: Color
    public let foreground: Color

    public init(branding: Branding) {
        self.branding = branding
        primary = Color(light: branding.primaryColor, dark: branding.dark?.primaryColor)
        background = Color(light: branding.backgroundColor, dark: branding.dark?.backgroundColor)
        foreground = Color(light: branding.foregroundColor, dark: branding.dark?.foregroundColor)
    }

    public var colorScheme: ColorScheme? {
        switch branding.appearance {
        case .light: return .light
        case .dark: return .dark
        case .system, .none: return nil
        }
    }

    public var logo: Image? {
        branding.logoImage.map { Image($0) }
    }
}

extension Color {
    /// A color that follows light and dark mode when a dark value is given.
    init(light: String, dark: String?) {
        let lightColor = Color(rgba: RGBAColor(hex: light))
        guard let dark else { self = lightColor; return }
        let darkColor = Color(rgba: RGBAColor(hex: dark))
        #if os(iOS)
        self = Color(UIColor { UIColor($0.userInterfaceStyle == .dark ? darkColor : lightColor) })
        #else
        self = Color(NSColor(name: nil) { NSColor($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? darkColor : lightColor) })
        #endif
    }

    init(rgba: RGBAColor?) {
        guard let rgba else { self = .accentColor; return }
        self = Color(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: rgba.alpha)
    }
}

private struct ShellThemeKey: EnvironmentKey {
    static let defaultValue: ShellTheme? = nil
}

extension EnvironmentValues {
    public var shellTheme: ShellTheme? {
        get { self[ShellThemeKey.self] }
        set { self[ShellThemeKey.self] = newValue }
    }
}
