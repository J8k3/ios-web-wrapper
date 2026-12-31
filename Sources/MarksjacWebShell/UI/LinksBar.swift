import SwiftUI

/// Links to the app's privacy policy and support page, below the app's content so they
/// never cover it. The App Store requires the privacy policy to be reachable inside the app.
struct LinksBar: View {
    struct Item: Equatable {
        let title: String
        let url: URL
    }

    let items: [Item]
    let theme: ShellTheme
    @Environment(\.openURL) private var openURL

    /// The links an app has set, in the order they are shown.
    static func items(for branding: Branding) -> [Item] {
        [("Privacy policy", branding.privacyPolicyURL), ("Support", branding.supportURL)]
            .compactMap { title, url in url.map { Item(title: title, url: $0) } }
    }

    var body: some View {
        HStack(spacing: 28) {
            ForEach(items, id: \.title) { item in
                Button { openURL(item.url) } label: {
                    Text(item.title)
                        .font(.footnote)
                        .foregroundColor(theme.foreground)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isLink)
                .accessibilityHint("Opens in your browser")
            }
        }
        .frame(maxWidth: .infinity)
        .background(theme.background.ignoresSafeArea())
    }
}
