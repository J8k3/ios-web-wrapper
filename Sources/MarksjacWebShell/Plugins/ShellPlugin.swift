import SwiftUI

/// A native feature an app can be built from. A plugin provides the app's first
/// screen and reads its own settings from `start.settings` in shell.json.
///
/// To add one: write a type conforming to `ShellPlugin`, add it to the app's
/// plugin list in its `App` struct, and set `start.plugin` to its `id`.
public protocol ShellPlugin {
    static var id: String { get }
    @MainActor static func makeRootView(context: ShellContext) throws -> AnyView
}

/// What a plugin is given to build its screens.
public struct ShellContext {
    public let configuration: ShellConfiguration
    public let bundleIdentifier: String

    public var branding: Branding { configuration.branding }

    public func settings<T: Decodable>(as type: T.Type) throws -> T {
        try configuration.startSettings(as: type)
    }
}

public enum ShellPlugins {
    /// The plugins that ship with the shell.
    public static let builtIn: [ShellPlugin.Type] = [WebsitePlugin.self]
}
