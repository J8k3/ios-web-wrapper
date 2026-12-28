# AGENTS.md (Marksjac Web Shell)

A reusable Swift package and toolset that turns a website into a branded iOS app. It holds
no real app: each app lives in its own repo and depends on this one. README.md covers use.

## Layout

- `Package.swift`, `Sources/MarksjacWebShell/`, `Tests/`: the library and its unit tests.
- `Sources/check-shell-config/`: Mac command that validates a `shell.json`. `release.sh` runs it.
- `Example/`: a complete app and the template for new ones. `project.yml` is the XcodeGen
  spec; the `.xcodeproj` is generated and git-ignored, so edit `project.yml`.
- `scripts/`: run from an app's own folder, never tied to one app.

## Build and test

- `swift test` (macOS, Xcode toolchain).
- Example: `cd Example && xcodegen generate`, then
  `xcodebuild -project ExampleApp.xcodeproj -scheme ExampleApp -destination 'generic/platform=iOS Simulator' -derivedDataPath <scratch> CODE_SIGNING_ALLOWED=NO build`
- CI runs both on pushes to `main` and pull requests.

## Rules

- Keep it generic. No app names, addresses, bundle IDs, keys or device protocols here:
  they belong in the app's repo, as `shell.json`, `project.yml` or a plugin.
- Apps outside this repo use the `public` API and run the scripts. Treat a change to either,
  or to the `shell.json` format, as a breaking change.
- `shell.json` is bundled and covered by the code signature on purpose (it decides which
  hosts the app trusts). Never fetch configuration at runtime.
- App Transport Security stays on. Navigation stays inside the configured scope.
- There is deliberately no JavaScript-to-native bridge. Adding one is a design change:
  update `SECURITY.md` first.
- Build secrets are SSM parameter names only. Never print or commit a value, a team ID or
  signing material.
- Artwork is drawn in `Example/Artwork/*.svg` and rendered with `scripts/render-svg.swift`;
  change the SVG, not the PNG.

## Releases

A release is a signed Git tag (`0.1.0`, no `v`) on a `main` commit with green CI, plus a GitHub
release with notes and no attached files. Update the version in README.md first. Before 1.0, a
breaking change needs a new minor version. Tag and publish only when the owner says so.
