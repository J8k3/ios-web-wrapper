import SwiftUI
import WebKit
import os

/// Everything that defines one web view's security envelope.
public struct WebContentConfiguration {
    public var initialRequest: URLRequest
    public var policy: NavigationPolicy
    /// Scripts injected at document start into the main frame only.
    public var userScripts: [String]
    /// Cookies stored before the first request, so every request carries them.
    public var cookies: [HTTPCookie]
    /// When false the web view keeps cookies, storage and cache in memory only,
    /// and everything is discarded when the screen closes.
    public var persistsWebsiteData: Bool
    public var trust: TrustPolicy
    public var allowsPullToRefresh: Bool

    public init(initialRequest: URLRequest, policy: NavigationPolicy, userScripts: [String] = [], cookies: [HTTPCookie] = [],
                persistsWebsiteData: Bool, trust: TrustPolicy = .system, allowsPullToRefresh: Bool = true) {
        self.initialRequest = initialRequest
        self.policy = policy
        self.userScripts = userScripts
        self.cookies = cookies
        self.persistsWebsiteData = persistsWebsiteData
        self.trust = trust
        self.allowsPullToRefresh = allowsPullToRefresh
    }
}

public struct WebLoadFailure: Equatable {
    public enum Kind: Equatable {
        /// The device has no connection.
        case offline
        /// The device may be online, but the server didn't answer.
        case unreachable
        case certificate
        case other
    }

    public let message: String
    public let kind: Kind
    public var isCertificateProblem: Bool { kind == .certificate }
    /// Worth trying again by itself once the connection changes.
    public var isConnectionProblem: Bool { kind == .offline || kind == .unreachable }

    init(message: String, kind: Kind) {
        self.message = message
        self.kind = kind
    }

    /// Nil when nothing went wrong: a load that was cancelled or blocked on purpose.
    init?(error: Error) {
        let error = error as NSError
        if error.domain == "WebKitErrorDomain" && error.code == 102 { return nil }
        guard error.domain == NSURLErrorDomain else {
            self.init(message: error.localizedDescription, kind: .other)
            return
        }
        switch error.code {
        case NSURLErrorCancelled:
            return nil
        case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff:
            self.init(message: "This app needs an internet connection. Connect to Wi-Fi or cellular data, and it will open by itself.", kind: .offline)
        case NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost, NSURLErrorDNSLookupFailed:
            self.init(message: "This app needs an internet connection. Yours may be weak, or the service may be down. Try again in a moment.", kind: .unreachable)
        case NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid, NSURLErrorSecureConnectionFailed:
            self.init(message: error.localizedDescription, kind: .certificate)
        default:
            self.init(message: error.localizedDescription, kind: .other)
        }
    }
}

/// A JavaScript alert/confirm/prompt waiting for the person to answer.
public struct WebDialog: Identifiable {
    public enum Kind {
        case alert(completion: () -> Void)
        case confirm(completion: (Bool) -> Void)
        case prompt(defaultText: String, completion: (String?) -> Void)
    }

    public let id = UUID()
    /// The host that asked, shown as the title so a page can't pass its text off
    /// as a message from the app itself.
    public let origin: String
    public let message: String
    public let kind: Kind
}

/// Observable state and actions for one web view.
@MainActor
public final class WebViewController: ObservableObject {
    @Published public internal(set) var isLoading = false
    @Published public internal(set) var progress: Double = 0
    @Published public internal(set) var canGoBack = false
    /// True once a page has loaded, and from then on.
    @Published public internal(set) var hasLoaded = false
    @Published public internal(set) var failure: WebLoadFailure?
    @Published public var dialog: WebDialog?
    /// True while the web view holds a page that a failure screen may be covering.
    @Published var hasPage = false

    weak var webView: WKWebView?
    var initialRequest: URLRequest?
    var openExternally: (URL) -> Void = { _ in }
    private var connection: ConnectionMonitor?

    public init() {
        connection = ConnectionMonitor { [weak self] in self?.retryAfterConnectionProblem() }
    }

    /// Loads again if the last attempt failed for lack of a connection.
    func retryAfterConnectionProblem() {
        if failure?.isConnectionProblem == true { reload() }
    }

    /// Goes back to the page the failure screen is covering.
    func dismissFailure() {
        if hasPage { failure = nil }
    }

    public func reload() {
        failure = nil
        guard let webView else { return }
        if webView.url == nil, let initialRequest {
            webView.load(initialRequest)
        } else {
            webView.reload()
        }
    }

    public func goBack() {
        webView?.goBack()
    }
}

#if os(iOS)
typealias PlatformViewRepresentable = UIViewRepresentable
#else
typealias PlatformViewRepresentable = NSViewRepresentable
#endif

/// A WKWebView locked down for hosting a single app's or device's web content.
public struct WebContainerView: PlatformViewRepresentable {
    let configuration: WebContentConfiguration
    let controller: WebViewController

    public init(configuration: WebContentConfiguration, controller: WebViewController) {
        self.configuration = configuration
        self.controller = controller
    }

    public func makeCoordinator() -> WebCoordinator {
        WebCoordinator(configuration: configuration, controller: controller)
    }

    #if os(iOS)
    public func makeUIView(context: Context) -> WKWebView { context.coordinator.makeWebView() }
    public func updateUIView(_ webView: WKWebView, context: Context) {}
    public static func dismantleUIView(_ webView: WKWebView, coordinator: WebCoordinator) { coordinator.tearDown(webView) }
    #else
    public func makeNSView(context: Context) -> WKWebView { context.coordinator.makeWebView() }
    public func updateNSView(_ webView: WKWebView, context: Context) {}
    public static func dismantleNSView(_ webView: WKWebView, coordinator: WebCoordinator) { coordinator.tearDown(webView) }
    #endif
}

@MainActor
public final class WebCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let configuration: WebContentConfiguration
    private let controller: WebViewController
    private var observations: [NSKeyValueObservation] = []
    private let log = Logger(subsystem: "MarksjacWebShell", category: "web")
    #if os(iOS)
    private weak var refreshControl: UIRefreshControl?
    #endif

    init(configuration: WebContentConfiguration, controller: WebViewController) {
        self.configuration = configuration
        self.controller = controller
    }

    func makeWebView() -> WKWebView {
        let webConfiguration = WKWebViewConfiguration()
        webConfiguration.websiteDataStore = configuration.persistsWebsiteData ? .default() : .nonPersistent()
        webConfiguration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webConfiguration.preferences.isFraudulentWebsiteWarningEnabled = true
        if #available(iOS 14.5, macOS 11.3, *) {
            webConfiguration.preferences.isTextInteractionEnabled = true
        }
        #if os(iOS)
        webConfiguration.dataDetectorTypes = []
        webConfiguration.allowsInlineMediaPlayback = true
        #endif

        let userContent = WKUserContentController()
        for source in configuration.userScripts {
            userContent.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        webConfiguration.userContentController = userContent

        let webView = WKWebView(frame: .zero, configuration: webConfiguration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        #if os(iOS)
        webView.allowsLinkPreview = false
        if configuration.allowsPullToRefresh {
            let refresh = UIRefreshControl()
            refresh.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
            webView.scrollView.refreshControl = refresh
            refreshControl = refresh
        }
        #endif
        if #available(iOS 16.4, macOS 13.3, *) {
            #if DEBUG
            webView.isInspectable = true
            #else
            webView.isInspectable = false
            #endif
        }

        observations = [
            webView.observe(\.estimatedProgress) { [weak self] view, _ in
                Task { @MainActor in self?.controller.progress = view.estimatedProgress }
            },
            webView.observe(\.isLoading) { [weak self] view, _ in
                Task { @MainActor in self?.controller.isLoading = view.isLoading }
            },
            webView.observe(\.canGoBack) { [weak self] view, _ in
                Task { @MainActor in self?.controller.canGoBack = view.canGoBack }
            }
        ]

        controller.webView = webView
        controller.initialRequest = configuration.initialRequest
        load(configuration.initialRequest, after: configuration.cookies, in: webView)
        return webView
    }

    private func load(_ request: URLRequest, after cookies: [HTTPCookie], in webView: WKWebView) {
        guard !cookies.isEmpty else {
            webView.load(request)
            return
        }
        Task { @MainActor [weak webView] in
            for cookie in cookies {
                guard let webView else { return }
                await webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie)
            }
            webView?.load(request)
        }
    }

    func tearDown(_ webView: WKWebView) {
        observations.removeAll()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllUserScripts()
    }

    #if os(iOS)
    @objc private func handleRefresh() {
        controller.reload()
    }
    #endif

    private func endRefreshing() {
        #if os(iOS)
        refreshControl?.endRefreshing()
        #endif
    }

    // MARK: Navigation

    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        let userInitiated = navigationAction.navigationType == .linkActivated || navigationAction.targetFrame == nil
        let url = navigationAction.request.url
        switch configuration.policy.decide(url: url, isMainFrame: isMainFrame, isUserInitiated: userInitiated) {
        case .allow:
            decisionHandler(.allow)
        case .openExternally:
            if let url { controller.openExternally(url) }
            decisionHandler(.cancel)
        case .cancel:
            log.notice("Blocked navigation to \(url?.absoluteString ?? "nil", privacy: .private)")
            decisionHandler(.cancel)
        }
    }

    public func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        // The site checks for this app's cookie and turned it down: explain, rather than show its blank error page.
        if !configuration.cookies.isEmpty, navigationResponse.isForMainFrame,
           let status = (navigationResponse.response as? HTTPURLResponse)?.statusCode, status == 401 || status == 403 {
            controller.failure = WebLoadFailure(message: "This version of the app can't open its content. Check for an app update, then try again.", kind: .other)
            endRefreshing()
            decisionHandler(.cancel)
            return
        }
        // No downloads: anything the web view can't display is dropped.
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }

    public func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let outcome = configuration.trust.evaluate(challenge)
        if outcome.rejectedForPinMismatch {
            controller.failure = WebLoadFailure(
                message: "This server presented a different security certificate than the one this app trusts. It may not be the server you think it is.",
                kind: .certificate)
        }
        completionHandler(outcome.disposition, outcome.credential)
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        controller.failure = nil
        controller.hasLoaded = true
        controller.hasPage = true
        endRefreshing()
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        controller.hasPage = false
        webView.reload()
    }

    private func handle(_ error: Error) {
        endRefreshing()
        if controller.failure?.isCertificateProblem == true { return }
        if let failure = WebLoadFailure(error: error) { controller.failure = failure }
    }

    // MARK: Windows and dialogs

    public func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // target="_blank" and window.open(): open in-scope pages here, the rest outside.
        let url = navigationAction.request.url
        switch self.configuration.policy.decide(url: url, isMainFrame: true, isUserInitiated: true) {
        case .allow: webView.load(navigationAction.request)
        case .openExternally: if let url { controller.openExternally(url) }
        case .cancel: break
        }
        return nil
    }

    private func originLabel(_ frame: WKFrameInfo) -> String {
        let origin = frame.securityOrigin
        return origin.port == 0 ? origin.host : "\(origin.host):\(origin.port)"
    }

    public func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        guard frame.isMainFrame else { completionHandler(); return }
        controller.dialog = WebDialog(origin: originLabel(frame), message: message, kind: .alert(completion: completionHandler))
    }

    public func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        guard frame.isMainFrame else { completionHandler(false); return }
        controller.dialog = WebDialog(origin: originLabel(frame), message: message, kind: .confirm(completion: completionHandler))
    }

    public func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void) {
        guard frame.isMainFrame else { completionHandler(nil); return }
        controller.dialog = WebDialog(origin: originLabel(frame), message: prompt, kind: .prompt(defaultText: defaultText ?? "", completion: completionHandler))
    }
}
