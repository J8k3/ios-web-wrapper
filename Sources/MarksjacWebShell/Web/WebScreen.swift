import SwiftUI

/// A web view with a progress bar, a retry screen and native dialogs.
public struct WebScreen: View {
    let configuration: WebContentConfiguration
    @ObservedObject var controller: WebViewController
    @Environment(\.openURL) private var openURL
    @Environment(\.shellTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @State private var promptText = ""

    public init(configuration: WebContentConfiguration, controller: WebViewController) {
        self.configuration = configuration
        self.controller = controller
    }

    public var body: some View {
        WebContainerView(configuration: configuration, controller: controller)
            .overlay(alignment: .top) {
                if controller.isLoading && controller.progress < 1 {
                    ProgressView(value: controller.progress)
                        .progressViewStyle(.linear)
                        .tint(theme?.primary)
                        .accessibilityLabel("Loading")
                }
            }
            .overlay {
                if let failure = controller.failure {
                    LoadFailureView(failure: failure, retry: { controller.reload() },
                                    goBack: controller.hasPage ? { controller.dismissFailure() } : nil)
                }
            }
            .onAppear {
                let open = openURL
                controller.openExternally = { open($0) }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active { controller.retryAfterConnectionProblem() }
            }
            .alert(dialogTitle, isPresented: dialogPresented, presenting: controller.dialog) { dialog in
                dialogActions(dialog)
            } message: { dialog in
                Text(dialog.message)
            }
    }

    private var dialogTitle: String {
        controller.dialog.map { "\($0.origin) says" } ?? ""
    }

    private var dialogPresented: Binding<Bool> {
        Binding(
            get: { controller.dialog != nil },
            set: { presented in
                // Dismissed without a button (e.g. the screen closed): answer "no".
                if !presented, let dialog = controller.dialog {
                    controller.dialog = nil
                    switch dialog.kind {
                    case .alert(let completion): completion()
                    case .confirm(let completion): completion(false)
                    case .prompt(_, let completion): completion(nil)
                    }
                }
            })
    }

    @ViewBuilder
    private func dialogActions(_ dialog: WebDialog) -> some View {
        switch dialog.kind {
        case .alert(let completion):
            Button("OK") { finish { completion() } }
        case .confirm(let completion):
            Button("Cancel", role: .cancel) { finish { completion(false) } }
            Button("OK") { finish { completion(true) } }
        case .prompt(let defaultText, let completion):
            TextField("", text: $promptText).onAppear { promptText = defaultText }
            Button("Cancel", role: .cancel) { finish { completion(nil) } }
            Button("OK") { let text = promptText; finish { completion(text) } }
        }
    }

    private func finish(_ answer: () -> Void) {
        controller.dialog = nil
        answer()
    }
}

struct LoadFailureView: View {
    let failure: WebLoadFailure
    let retry: () -> Void
    /// Set when there is still a page behind this screen.
    var goBack: (() -> Void)?
    @Environment(\.shellTheme) private var theme

    private var title: String {
        switch failure.kind {
        case .offline: return "Internet required"
        case .unreachable: return "Couldn't connect"
        case .certificate: return "Connection not trusted"
        case .other: return "Couldn't load"
        }
    }

    private var symbol: String {
        switch failure.kind {
        case .offline: return "wifi.slash"
        case .unreachable: return "wifi.exclamationmark"
        case .certificate: return "lock.trianglebadge.exclamationmark"
        case .other: return "exclamationmark.triangle"
        }
    }

    var body: some View {
        ZStack {
            (theme?.background ?? Color.clear).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: symbol)
                    .accessibilityHidden(true)
                    .font(.system(size: 44))
                    .foregroundStyle(failure.isCertificateProblem ? Color.red : (theme?.foreground ?? .primary))
                Text(title)
                    .font(.title3.weight(.semibold))
                Text(failure.message)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                if !failure.isCertificateProblem {
                    Button(action: retry) {
                        // The brand background reads clearly on the brand primary color the button is filled with.
                        Text("Try again").foregroundColor(theme?.background ?? .white)
                    }
                    .buttonStyle(.borderedProminent)
                }
                if let goBack, !failure.isCertificateProblem {
                    Button("Go back", action: goBack)
                }
            }
            .foregroundStyle(theme?.foreground ?? .primary)
            .padding(32)
        }
    }
}
