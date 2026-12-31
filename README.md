# Marksjac Web Shell

Turn a website into a branded iOS app without giving the page the run of the phone.
You supply a `shell.json`, an icon and three colors. The shell supplies a locked-down
`WKWebView`, a launch screen that carries into the first page, a no-connection screen, dark
mode, a cover for the app switcher, and a script that takes the app to TestFlight.

When a website alone isn't enough, write the native part as a plugin in your own repo.

Requires iOS 16 or later, and Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`) on a Mac.

## Layout

```
Package.swift                   The Swift package your app adds
Sources/MarksjacWebShell/
  Configuration/                shell.json loading and branding
  Web/                          Web view container, navigation policy, access cookie
  Security/                     Keychain token store, TLS certificate pinning
  Plugins/                      ShellPlugin protocol and the website plugin
  UI/                           Root view, theme, app-switcher cover
Sources/check-shell-config/     Command that validates a shell.json
Tests/                          Unit tests (Swift Testing)
Example/                        A complete app: copy it to start yours
scripts/                        Release, build secrets, artwork rendering
```

## Try the example

1. Install Xcode, open it once to finish setup, and run `brew install xcodegen`.
2. In `Example`, copy `Config/Signing.local.xcconfig.example` to
   `Config/Signing.local.xcconfig` and set your team ID. A free Apple Account works for
   your own phone. Git ignores this file.
3. In `Example`, run `xcodegen generate`, open `ExampleApp.xcodeproj`, choose a
   simulator or your iPhone, and press Run.
4. On an iPhone, turn on **Settings > Privacy & Security > Developer Mode** first. With a
   free account you may also need to trust your certificate under **Settings > General >
   VPN & Device Management**, and the app stops opening after 7 days.

## Make your own app

Keep each app in its own repo, next to a checkout of this one.

1. Copy `Example` to a new folder and make it a git repo. Copy this repo's
   `.gitignore` too, so your signing settings stay out of git.
2. In `project.yml`, change `name`, the target name and `PRODUCT_NAME` (all three must
   match), the display name and the bundle ID. A bundle ID can't be changed on an app
   record after its first upload.
3. In `project.yml`, replace the `MarksjacWebShell` package's `path` with a released version:
   ```yaml
   packages:
     MarksjacWebShell:
       url: https://github.com/J8k3/ios-web-wrapper
       exactVersion: 0.1.0
   ```
   The scripts aren't part of the package, so keep the checkout for those, on the same
   version.
4. Edit `Resources/shell.json`.
5. Edit `Artwork/*.svg` and render them. The icon must be 1024 x 1024 with no
   transparency, which `opaque` takes care of:
   ```
   swift ../ios-web-wrapper/scripts/render-svg.swift Artwork/icon.svg Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png 1024 opaque
   swift ../ios-web-wrapper/scripts/render-svg.swift Artwork/logo.svg Resources/Assets.xcassets/BrandLogo.imageset/BrandLogo.png 512
   ```
   The launch screen uses the logo and the `LaunchBackground` color, so match that color
   to `backgroundColor`.
6. Run `xcodegen generate`.

## shell.json

```jsonc
{
  "schemaVersion": 1,
  "branding": {
    "displayName": "Example",
    "primaryColor": "#1F6F8B",       // buttons and links
    "backgroundColor": "#F4F7F8",    // screens and the app-switcher cover
    "foregroundColor": "#1C2B33",    // text
    "dark": {                        // optional: the same three for dark mode
      "primaryColor": "#8CD3E8", "backgroundColor": "#10202A", "foregroundColor": "#E6F0F3"
    },
    "logoImage": "BrandLogo",        // asset catalog image name
    "appearance": "system",          // system | light | dark
    "privacyPolicyURL": "https://...",  // https only; the App Store requires both
    "supportURL": "https://..."
  },
  "start": {
    "plugin": "website",
    "settings": {
      "url": "https://example.com/",
      "allowedHosts": ["example.com", ".example.com"],  // the rest opens in Safari
      "persistWebsiteData": true,    // keep cookies and storage between launches
      "pullToRefresh": true
    }
  }
}
```

`example.com` in `allowedHosts` matches only that host. `.example.com` matches its
subdomains, but not `example.com` itself.

The file is bundled with the app on purpose. It decides which hosts the app trusts, so
your code signature has to cover it, and the shell never downloads it.

`privacyPolicyURL` and `supportURL` appear as links in a strip below the app's content, on every
screen, and open in the browser. Leave both out and there is no strip. The App Store wants the
privacy policy inside the app and both addresses in App Store Connect.

The app needs a connection. Without one it says so, and loads by itself when the connection
returns. If a refresh fails, the person can go back to the page they had.

Web storage belongs to the site's address. If you change `url` to another host, or
someone deletes the app, whatever the site kept there is gone.

### A website that only answers its app

`accessCookie` in the `website` settings names a cookie your site can check for. The app
stores it before the first request, for that exact host only, https only and hidden from
scripts. This keeps casual visitors out. It does not protect private data, because someone
determined can read the value out of the app (see SECURITY.md).

The value never goes in `shell.json` or git:

1. Put it in AWS SSM Parameter Store (letters, digits, `-` and `_`).
2. Create `build-secrets` in your app's folder with a line like
   `SITE_ACCESS_KEY=/my-app/access-key`. That is the parameter's name, not its value.
3. In `project.yml`, add an Info.plist property such as
   `SiteAccessKey: $(SITE_ACCESS_KEY)`.
4. In `shell.json`, add
   `"accessCookie": { "name": "app_key", "valueInfoKey": "SiteAccessKey" }`.

`scripts/with-secrets.sh <command>` supplies the value to one build, and
`scripts/release.sh` does it for you. A build without the value shows an error at launch,
so pressing Run in Xcode is not enough for such an app. The parameter is read from
us-east-1 unless you set `SECRETS_REGION`.

## Write a plugin

A plugin provides the app's first screen. It lives in your app's repo:

```swift
import MarksjacWebShell
import SwiftUI

enum HelloPlugin: ShellPlugin {
    static let id = "hello"

    struct Settings: Decodable { let greeting: String }

    @MainActor
    static func makeRootView(context: ShellContext) throws -> AnyView {
        AnyView(Text(try context.settings(as: Settings.self).greeting))
    }
}
```

Register it in your `App` with `ShellRootView(plugins: [HelloPlugin.self])` and set
`start.plugin` to its `id`. A plugin can build on the same parts the website plugin uses:

- `WebScreen` and `WebContentConfiguration`: a web view with its own navigation scope,
  cookies and scripts.
- `NavigationPolicy`: limits a web view to one origin or a list of https hosts.
- `TrustPolicy`: system trust, a pinned certificate, or trust on first use.
- `KeychainTokenStore` and `TokenInput`: storing and checking a credential.
- `shellTheme` in the SwiftUI environment: the app's colors and logo.

To use the library in a package of your own, add
`.package(url: "https://github.com/J8k3/ios-web-wrapper", exact: "0.1.0")` and the product
`.product(name: "MarksjacWebShell", package: "ios-web-wrapper")`.

There is deliberately no JavaScript-to-native bridge. Read SECURITY.md before adding one.

## Publish

Run these from your app's folder:

```
../ios-web-wrapper/scripts/release.sh --check       # what still blocks an App Store release
../ios-web-wrapper/scripts/release.sh --unsigned    # does the release build compile?
../ios-web-wrapper/scripts/release.sh --testflight  # upload for internal testers only
../ios-web-wrapper/scripts/release.sh --upload      # upload a build that can go to the App Store
```

Uploading needs a paid Apple Developer Program membership and an app record, which you
create in App Store Connect with your bundle ID. The first signed build also needs at least
one device registered on your team. The script sets the build number from the UTC time;
the version is `MARKETING_VERSION` in `project.yml`.

Apple can reject an app that is only a repackaged website (App Review guideline 4.2).
Plan for something the site can't do in a browser. SECURITY.md has a release checklist.

## Versions

Releases are Git tags, listed under
[Releases](https://github.com/J8k3/ios-web-wrapper/releases). Before 1.0, a new minor version
(0.2.0) may change the public API, the scripts or the `shell.json` format; a patch version
(0.1.1) won't.

## Test

`swift test` runs the unit tests on a Mac.
`swift run check-shell-config path/to/shell.json` checks a configuration.

## License

Copyright 2026 Jacob Marks. Licensed under the Apache License 2.0; see [LICENSE](LICENSE).
