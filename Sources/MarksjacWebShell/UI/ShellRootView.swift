import SwiftUI

/// The root of every branded app:
///
/// ```swift
/// @main struct ExampleApp: App {
///     var body: some Scene { WindowGroup { ShellRootView() } }
/// }
/// ```
public struct ShellRootView: View {
    private let content: Result<(ShellTheme, AnyView), ShellConfigurationError>

    @MainActor
    public init(plugins: [ShellPlugin.Type] = ShellPlugins.builtIn, bundle: Bundle = .main) {
        content = Self.build(plugins: plugins, bundle: bundle)
    }

    @MainActor
    private static func build(plugins: [ShellPlugin.Type], bundle: Bundle) -> Result<(ShellTheme, AnyView), ShellConfigurationError> {
        do {
            let configuration = try ShellConfiguration.load(bundle: bundle)
            guard let plugin = plugins.first(where: { $0.id == configuration.start.plugin }) else {
                throw ShellConfigurationError.unknownPlugin(configuration.start.plugin)
            }
            let context = ShellContext(configuration: configuration, bundleIdentifier: bundle.bundleIdentifier ?? "MarksjacWebShell")
            let view = try plugin.makeRootView(context: context)
            return .success((ShellTheme(branding: configuration.branding), view))
        } catch let error as ShellConfigurationError {
            return .failure(error)
        } catch {
            return .failure(.invalid(ShellConfiguration.describe(error)))
        }
    }

    public var body: some View {
        switch content {
        case .success(let (theme, view)):
            let links = LinksBar.items(for: theme.branding)
            VStack(spacing: 0) {
                view
                if !links.isEmpty { LinksBar(items: links, theme: theme) }
            }
                .environment(\.shellTheme, theme)
                .tint(theme.primary)
                .preferredColorScheme(theme.colorScheme)
                .modifier(PrivacyCover(theme: theme))
        case .failure(let error):
            ConfigurationErrorView(error: error)
        }
    }
}

/// Covers the app's content whenever it isn't active, so the app switcher
/// snapshot never shows a device page or anything typed into it.
struct PrivacyCover: ViewModifier {
    let theme: ShellTheme
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.overlay {
            if scenePhase != .active {
                BrandCover(theme: theme).accessibilityHidden(true)
            }
        }
    }
}

/// The app's logo on its background color.
struct BrandCover: View {
    let theme: ShellTheme

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            if let logo = theme.logo {
                logo.resizable().scaledToFit().frame(maxWidth: 120, maxHeight: 120)
            } else {
                Text(theme.branding.displayName).font(.largeTitle.weight(.semibold)).foregroundStyle(theme.foreground)
            }
        }
    }
}

struct ConfigurationErrorView: View {
    let error: ShellConfigurationError

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle)
            Text("This app is misconfigured").font(.headline)
            Text(error.description).font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .padding(32)
    }
}
