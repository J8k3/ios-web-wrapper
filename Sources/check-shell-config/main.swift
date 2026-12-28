import Foundation
import MarksjacWebShell

// Checks an app's shell.json the way the app does at launch, without building the app.
//   swift run check-shell-config path/to/shell.json
// A plugin from the app's own repo is not known here, so only the shared parts are checked for it.
guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: check-shell-config <shell.json>\n".utf8))
    exit(64)
}
do {
    let configuration = try ShellConfiguration.decode(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
    if configuration.start.plugin == WebsitePlugin.id {
        try WebsitePlugin.validate(configuration.startSettings(as: WebsitePlugin.Settings.self))
        print("shell.json is valid")
    } else {
        print("shell.json is valid; settings for the app's own plugin '\(configuration.start.plugin)' were not checked")
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
