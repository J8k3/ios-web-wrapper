import Foundation
import Testing
@testable import MarksjacWebShell

private let validBranding = ##"{"displayName":"Test","primaryColor":"#FFD15C","backgroundColor":"#0F1211","foregroundColor":"#F2F0E9"}"##

private func configData(start: String, branding: String = validBranding, schema: Int = 1) -> Data {
    Data(##"{"schemaVersion":\##(schema),"branding":\##(branding),"start":\##(start)}"##.utf8)
}

@Suite struct ConfigurationTests {
    @Test func decodesWebsiteSettings() throws {
        let configuration = try ShellConfiguration.decode(configData(start: ##"{"plugin":"website","settings":{"url":"https://example.com/","allowedHosts":["example.com"]}}"##))
        #expect(configuration.start.plugin == "website")
        let settings = try configuration.startSettings(as: WebsitePlugin.Settings.self)
        #expect(settings.url.host == "example.com")
    }

    @Test func rejectsBadColor() {
        let branding = ##"{"displayName":"T","primaryColor":"red","backgroundColor":"#000000","foregroundColor":"#FFFFFF"}"##
        #expect(throws: ShellConfigurationError.self) {
            try ShellConfiguration.decode(configData(start: ##"{"plugin":"website","settings":{}}"##, branding: branding))
        }
    }

    @Test func darkColorsAreOptionalAndChecked() throws {
        func branding(_ dark: String) -> String {
            ##"{"displayName":"T","primaryColor":"#000000","backgroundColor":"#FFFFFF","foregroundColor":"#000000","dark":{"primaryColor":"#FFFFFF","backgroundColor":"\##(dark)","foregroundColor":"#FFFFFF"}}"##
        }
        let start = ##"{"plugin":"website","settings":{}}"##
        #expect(try ShellConfiguration.decode(configData(start: start)).branding.dark == nil)
        #expect(try ShellConfiguration.decode(configData(start: start, branding: branding("#0E2633"))).branding.dark?.backgroundColor == "#0E2633")
        #expect(throws: ShellConfigurationError.self) {
            try ShellConfiguration.decode(configData(start: start, branding: branding("navy")))
        }
    }

    @Test func rejectsInsecurePrivacyURL() {
        let branding = ##"{"displayName":"T","primaryColor":"#000000","backgroundColor":"#000000","foregroundColor":"#FFFFFF","privacyPolicyURL":"http://x.com"}"##
        #expect(throws: ShellConfigurationError.self) {
            try ShellConfiguration.decode(configData(start: ##"{"plugin":"website","settings":{}}"##, branding: branding))
        }
    }

    @Test func rejectsUnknownSchema() {
        #expect(throws: ShellConfigurationError.unsupportedSchemaVersion(2)) {
            try ShellConfiguration.decode(configData(start: ##"{"plugin":"x","settings":{}}"##, schema: 2))
        }
    }

    /// The example app is the template for new apps, so it has to stay valid.
    @Test func exampleConfigIsValid() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        let configuration = try ShellConfiguration.decode(Data(contentsOf: root.appendingPathComponent("Example/Resources/shell.json")))
        #expect(configuration.start.plugin == WebsitePlugin.id)
        try WebsitePlugin.validate(configuration.startSettings(as: WebsitePlugin.Settings.self))
    }

    @Test(arguments: [
        ##"{"url":"http://example.com/"}"##,
        ##"{"url":"https://example.com/","allowedHosts":["other.example"]}"##,
        ##"{"url":"https://example.com/","allowedHosts":["not a host"]}"##
    ])
    func badWebsiteSettingsRejected(json: String) throws {
        let settings = try JSONDecoder().decode(WebsitePlugin.Settings.self, from: Data(json.utf8))
        #expect(throws: ShellConfigurationError.self) { try WebsitePlugin.validate(settings) }
    }

    @Test func hexColor() {
        #expect(abs((RGBAColor(hex: "#FF000080")?.alpha ?? 0) - 128.0 / 255) < 0.001)
        #expect(RGBAColor(hex: "#00FF00")?.green == 1)
        #expect(RGBAColor(hex: "00FF00") == nil)
        #expect(RGBAColor(hex: "#GG0000") == nil)
    }
}

@Suite struct NavigationPolicyTests {
    let device = NavigationPolicy(scope: .origin(WebOrigin(url: URL(string: "http://192.168.1.20:8766/")!)!))
    let site = NavigationPolicy(scope: .hosts([HostRule("example.com")!, HostRule(".example.com")!]))

    @Test func deviceOriginOnly() {
        #expect(device.decide(url: URL(string: "http://192.168.1.20:8766/reminders"), isMainFrame: true, isUserInitiated: false) == .allow)
        // Same host, different port or scheme: a different origin.
        #expect(device.decide(url: URL(string: "http://192.168.1.20:8080/"), isMainFrame: true, isUserInitiated: false) == .cancel)
        #expect(device.decide(url: URL(string: "https://192.168.1.20:8766/"), isMainFrame: true, isUserInitiated: false) == .cancel)
    }

    @Test func outsideLinksOpenExternallyOnlyWhenTapped() {
        #expect(device.decide(url: URL(string: "https://evil.example/"), isMainFrame: true, isUserInitiated: true) == .openExternally)
        #expect(device.decide(url: URL(string: "https://evil.example/"), isMainFrame: true, isUserInitiated: false) == .cancel)
    }

    @Test(arguments: ["javascript:alert(1)", "file:///etc/passwd", "data:text/html,hi", "about:config", "custom-scheme://x"])
    func dangerousSchemesBlocked(url: String) {
        #expect(device.decide(url: URL(string: url), isMainFrame: true, isUserInitiated: true) == .cancel)
    }

    @Test func aboutBlankAllowed() {
        #expect(device.decide(url: URL(string: "about:blank"), isMainFrame: false, isUserInitiated: false) == .allow)
    }

    @Test func hostRules() {
        #expect(site.decide(url: URL(string: "https://example.com/a"), isMainFrame: true, isUserInitiated: false) == .allow)
        #expect(site.decide(url: URL(string: "https://www.example.com/"), isMainFrame: true, isUserInitiated: false) == .allow)
        #expect(site.decide(url: URL(string: "http://example.com/"), isMainFrame: true, isUserInitiated: false) == .cancel)
        #expect(site.decide(url: URL(string: "https://notexample.com/"), isMainFrame: true, isUserInitiated: false) == .cancel)
        #expect(site.decide(url: URL(string: "https://example.com.evil.net/"), isMainFrame: true, isUserInitiated: false) == .cancel)
        #expect(HostRule("not a host") == nil)
        #expect(HostRule(".com") == nil)
    }
}

@Suite struct InjectionTests {
    @Test func originSerialization() {
        #expect(WebOrigin(url: URL(string: "http://Device.local:8766/x")!)?.serialized == "http://device.local:8766")
        #expect(WebOrigin(url: URL(string: "https://example.com:443/")!)?.serialized == "https://example.com")
        #expect(WebOrigin(url: URL(string: "http://[fe80::1]:8080/")!)?.serialized == "http://[fe80::1]:8080")
    }

    @Test func scriptEscapesHostileToken() {
        let origin = WebOrigin(url: URL(string: "http://10.0.0.2:8766/")!)!
        let token = "\"); alert('x'); //\u{2028}</script>"
        let script = UserScriptBuilder.localStorageWrite(key: "app_token", value: token, origin: origin)
        // The token appears only as one escaped string literal that decodes back to itself.
        let literal = UserScriptBuilder.jsString(token)
        #expect(script.contains(literal))
        let decoded = try? JSONSerialization.jsonObject(with: Data(literal.utf8), options: [.fragmentsAllowed]) as? String
        #expect(decoded == token)
        #expect(literal.contains(#"\"); alert"#))
        #expect(!script.contains("\u{2028}"))
        #expect(script.contains(#""http:\/\/10.0.0.2:8766""#) || script.contains(#""http://10.0.0.2:8766""#))
    }

    @Test func tokenInput() {
        #expect(TokenInput.normalize("  abc123 \n") == "abc123")
        #expect(TokenInput.normalize("abc\r\nX-Evil: 1") == nil)
        #expect(TokenInput.normalize("   ") == nil)
        #expect(TokenInput.normalize(String(repeating: "a", count: TokenInput.maximumLength + 1)) == nil)
    }
}

@Suite struct AccessCookieTests {
    let access = AccessCookie(name: "app_key", valueInfoKey: "SiteAccessKey")
    let url = URL(string: "https://game.example.com/")!

    @Test func cookieIsLockedDown() throws {
        let cookie = try access.cookie(value: "abc-123_X", for: url)
        #expect(cookie.name == "app_key")
        #expect(cookie.value == "abc-123_X")
        // No leading dot: sent to this exact host, not to its subdomains.
        #expect(cookie.domain == "game.example.com")
        #expect(cookie.path == "/")
        #expect(cookie.isSecure)
        #expect(cookie.isHTTPOnly)
        #expect((cookie.expiresDate ?? .distantPast) > Date())
    }

    @Test(arguments: [nil, "", "$(SITE_ACCESS_KEY)", "a; Domain=example.com", "a\r\nb"])
    func badValuesRejected(value: String?) {
        #expect(throws: ShellConfigurationError.self) { try access.cookie(value: value, for: url) }
    }

    @Test func plainHTTPRejected() {
        #expect(throws: ShellConfigurationError.self) {
            try access.cookie(value: "abc", for: URL(string: "http://game.example.com/")!)
        }
    }
}

@Suite struct SecurityTests {
    @Test func hostValidation() {
        #expect(HostName.isValid("device.local"))
        #expect(HostName.isValid("192.168.1.20"))
        #expect(HostName.isValid("fe80::1"))
        #expect(!HostName.isValid("evil.com/path"))
        #expect(!HostName.isValid("user@host"))
        #expect(!HostName.isValid("host name"))
        #expect(!HostName.isValid(""))
    }

    @Test func fingerprintCompare() {
        #expect(TrustPolicy.fingerprintsMatch("AB:CD", "abcd"))
        #expect(!TrustPolicy.fingerprintsMatch("abcd", "abce"))
        #expect(!TrustPolicy.fingerprintsMatch("", ""))
        #expect(TrustPolicy.displayFingerprint("abcd12") == "AB:CD:12")
    }
}

@Suite struct LinksTests {
    private func branding(_ extra: String) throws -> Branding {
        try JSONDecoder().decode(Branding.self, from: Data((validBranding.dropLast() + extra + "}").utf8))
    }

    @Test func showsOnlyTheLinksThatAreSet() throws {
        #expect(LinksBar.items(for: try branding("")).isEmpty)
        #expect(LinksBar.items(for: try branding(##","supportURL":"https://example.com/help""##)).map(\.title) == ["Support"])
        let both = LinksBar.items(for: try branding(##","supportURL":"https://example.com/help","privacyPolicyURL":"https://example.com/privacy""##))
        #expect(both.map(\.title) == ["Privacy policy", "Support"])
        #expect(both.map(\.url.path) == ["/privacy", "/help"])
    }
}

@MainActor @Suite struct ConnectionTests {
    private func failure(_ code: Int) -> WebLoadFailure? {
        WebLoadFailure(error: NSError(domain: NSURLErrorDomain, code: code))
    }

    @Test func sortsFailures() {
        #expect(failure(NSURLErrorNotConnectedToInternet)?.kind == .offline)
        #expect(failure(NSURLErrorNotConnectedToInternet)?.message.contains("needs an internet connection") == true)
        #expect(failure(NSURLErrorTimedOut)?.kind == .unreachable)
        #expect(failure(NSURLErrorServerCertificateUntrusted)?.kind == .certificate)
        #expect(failure(NSURLErrorBadServerResponse)?.kind == .other)
        #expect(failure(NSURLErrorCancelled) == nil)
        #expect(WebLoadFailure(error: NSError(domain: "WebKitErrorDomain", code: 102)) == nil)
    }

    @Test func reportsOnlyAReturnOfTheConnection() {
        var count = 0
        let monitor = ConnectionMonitor { count += 1 }
        monitor.update(isOnline: false)
        #expect(count == 0)
        monitor.update(isOnline: true)
        monitor.update(isOnline: true)
        #expect(count == 1)
    }

    @Test func retriesOnlyConnectionProblems() {
        let controller = WebViewController()
        controller.failure = WebLoadFailure(message: "", kind: .certificate)
        controller.retryAfterConnectionProblem()
        #expect(controller.failure != nil)
        controller.failure = WebLoadFailure(message: "", kind: .offline)
        controller.retryAfterConnectionProblem()
        #expect(controller.failure == nil)
    }

    @Test func failureStaysWhenThereIsNoPageBehindIt() {
        let controller = WebViewController()
        controller.failure = WebLoadFailure(message: "", kind: .offline)
        controller.dismissFailure()
        #expect(controller.failure != nil)
        controller.hasPage = true
        controller.dismissFailure()
        #expect(controller.failure == nil)
    }
}
