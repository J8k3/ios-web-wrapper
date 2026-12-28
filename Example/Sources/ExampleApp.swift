import MarksjacWebShell
import SwiftUI

@main
struct ExampleApp: App {
    var body: some Scene {
        WindowGroup {
            ShellRootView(plugins: ShellPlugins.builtIn)
        }
    }
}
