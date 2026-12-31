# Security

## What the shell protects

| Asset | Threat | Protection |
|---|---|---|
| Web view | Steered to a hostile site | Navigation is limited to a list of https hosts, or to one exact origin. Other links open in Safari only when tapped; redirects and script-driven navigations to other hosts are blocked. `javascript:`, `file:`, `data:` and custom schemes are blocked. Embedded https frames are allowed, but never receive the app's scripts. |
| | Unwanted windows and files | Scripts can't open windows on their own; a tapped `target="_blank"` link follows the same rules. Downloads are dropped. |
| | Debugged in production | Web Inspector is on in Debug builds only. |
| | JS dialogs impersonating the app | `alert`, `confirm` and `prompt` are shown natively with the page's host as the title. Dialogs from embedded frames are refused. |
| Screen contents | Visible in the app switcher | A branded cover replaces the content whenever the app is not active. |
| Network | Plain http | App Transport Security stays on, and the website plugin accepts only https. |
| Configuration | Tampering | `shell.json` is bundled and covered by the app's signature, never fetched, and validated at launch. |
| Site access key | Read out of the app | **Not prevented.** The key in `accessCookie` ships inside the app, so it keeps casual visitors out and nothing more. Never put private data behind it. It stays out of git and `shell.json`. Changing it locks out installed apps until they update. App Attest with short-lived signed cookies would be the stronger design. |

## Building blocks for plugins

These do nothing until a plugin uses them.

- `KeychainTokenStore` keeps credentials `WhenUnlockedThisDeviceOnly`: not in backups, not
  moved to a new phone, unreadable while locked.
- `TokenInput` rejects anything that can't travel in an HTTP header.
- `UserScriptBuilder.localStorageWrite` hands a credential to a page only in the main frame
  and only when `location.origin` matches exactly. Every value is JSON-encoded, so a hostile
  one can't break out of the script. Scripts on that page can still read it. Use it with
  `persistsWebsiteData: false` so WebKit doesn't write it to disk.
- `TrustPolicy.pinned` accepts one certificate only. `trustOnFirstUse` is for the first
  contact with a device that can't have a public certificate, never afterwards.

## No JavaScript bridge (keep it that way until needed)

If web pages ever call native code, the bridge must:

- use a separate `WKContentWorld`, or check `message.frameInfo.securityOrigin` on every
  message, and accept messages from the main frame on the allowed origin only;
- validate every argument as untrusted input and expose narrow, specific commands, never
  "run anything".

## Release checklist

- [ ] Apple Developer Program membership. The seller name on the store comes from it, so
      selling as a company needs an organization account.
- [ ] One bundle ID, listing, privacy label and review per app.
- [ ] Guideline 4.2 (minimum functionality): the app does something the website can't do in
      a browser.
- [ ] Guideline 4.3 (spam): many near-identical apps from one account can be rejected.
- [ ] Privacy policy URL and support URL, in `shell.json` (shown in the app) and App Store Connect.
- [ ] Opened in airplane mode: it says the internet is required, and loads when the connection returns.
- [ ] Privacy label: the shell collects nothing, but the label must also cover what the
      **website** collects (analytics, accounts).
- [ ] Export compliance: `ITSAppUsesNonExemptEncryption = false` is set, which is meant for
      apps that use only Apple's standard TLS.
- [ ] Your own icon, logo and colors.
- [ ] Tested on iOS 16 and the newest iOS, iPhone and iPad, light and dark mode, large text
      and VoiceOver.
- [ ] If a plugin stores credentials: decide what happens on reinstall. Keychain items can
      survive an app delete.

## Reporting a problem

Please report a vulnerability privately with **Security > Report a vulnerability** on
GitHub, not in a public issue.
