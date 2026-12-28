// swift-tools-version:5.9
import PackageDescription

// The reusable shell library every branded app links. It holds no app-specific
// code: each app supplies its own shell.json, assets and Info.plist entries.
// macOS is listed only so the library and its tests build with `swift test`
// on a Mac without the iOS SDK; the shipping target is iOS.
let package = Package(
    name: "MarksjacWebShell",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "MarksjacWebShell", targets: ["MarksjacWebShell"])
    ],
    targets: [
        .target(name: "MarksjacWebShell"),
        // Mac command used by scripts/release.sh and CI; apps never link it.
        .executableTarget(name: "check-shell-config", dependencies: ["MarksjacWebShell"]),
        .testTarget(name: "MarksjacWebShellTests", dependencies: ["MarksjacWebShell"])
    ]
)
