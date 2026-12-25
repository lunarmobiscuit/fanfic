import SwiftUI
import WebKit

/// Shows a story's page on fanfiction.net inside the app, with a button to open
/// the same page in Safari. It shares the app's sign-in with the downloader.
struct StoryBrowser: View {
    let story: Story
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var holder = WebViewHolder()

    private var address: URL { story.link.url(chapter: story.inDownloads ? story.lastChapter : 1) }

    var body: some View {
        NavigationStack {
            BrowserPage(address: address, holder: holder)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(story.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Back", systemImage: "chevron.backward") { holder.view?.goBack() }
                        Button("Forward", systemImage: "chevron.forward") { holder.view?.goForward() }
                        Button("Reload", systemImage: "arrow.clockwise") { holder.view?.reload() }
                        Button("Open in Safari", systemImage: "safari") {
                            openURL(holder.view?.url ?? address)
                        }
                    }
                }
        }
    }
}

/// Lets the toolbar reach the web view that BrowserPage makes.
final class WebViewHolder {
    var view: WKWebView?
}

private struct BrowserPage: UIViewRepresentable {
    let address: URL
    let holder: WebViewHolder

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero) // The default store, so the app's sign-in applies.
        view.allowsBackForwardNavigationGestures = true
        view.load(URLRequest(url: address))
        holder.view = view
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// Asks for a rating. When `finishing`, the story is being marked as read.
/// The rating pop-up: Not Good and a row of three stars in a small card near the top of the screen.
/// Tapping outside it closes it without changing anything.
struct RatingPopup: View {
    let story: Story
    let finishing: Bool
    let onChoose: (Rating?) -> Void
    let onClose: () -> Void

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                Color.black.opacity(0.25)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onClose)
                    .accessibilityLabel("Close")
                    .accessibilityAddTraits(.isButton)
                card
                    .padding(.top, geometry.size.height / 6)
            }
        }
        .transition(.opacity)
    }

    private var card: some View {
        VStack(spacing: 18) {
            Text(finishing ? "Finished “\(story.title)”" : "Rate “\(story.title)”")
                .font(.headline)
                .multilineTextAlignment(.center)
            if finishing {
                Text("It moves to your Read stories, and its downloaded chapters are removed from this iPad.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            // Tapping the second star gives two stars, and so on.
            HStack(spacing: 14) {
                let isNotGood = story.rating == .notGood
                Button { onChoose(isNotGood && !finishing ? nil : .notGood) } label: {
                    NotGoodStar(isLit: isNotGood)
                        .font(.system(size: 36))
                        .frame(minWidth: 56, minHeight: 50)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Rating.notGood.label)
                .accessibilityAddTraits(isNotGood ? .isSelected : [])
                ForEach(Rating.starred) { rating in
                    let chosen = story.rating == rating
                    let lit = rating.stars <= (story.rating?.stars ?? 0)
                    Button {
                        // Tapping the current rating again clears it, except when finishing.
                        onChoose(chosen && !finishing ? nil : rating)
                    } label: {
                        Image(systemName: lit ? "star.fill" : "star")
                            .font(.system(size: 36))
                            .foregroundStyle(lit ? Color.accentColor : Color.secondary)
                            .frame(minWidth: 56, minHeight: 50)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(rating.label)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            if finishing {
                Button(story.rating == nil ? "Skip Rating" : "Keep Rating") { onChoose(nil) }
                    .font(.subheadline)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .frame(maxWidth: 420)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 20, y: 6)
        .padding(.horizontal, 24)
    }
}
