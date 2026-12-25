import SwiftUI
import WebKit

@main
struct FicReaderApp: App {
    @State private var library: Library
    @State private var downloader: Downloader
    @State private var bestOf = BestOfLibrary()

    init() {
        let library = Library()
        _library = State(initialValue: library)
        _downloader = State(initialValue: Downloader(library: library))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(downloader)
                .environment(bestOf)
        }
    }
}

/// Keeps the download page alive behind the library, so stories can be read
/// while others download, and brings it forward when it needs attention.
struct RootView: View {
    @Environment(Downloader.self) private var downloader
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    /// What came of a file the Mac app sent, shown until dismissed.
    @State private var importMessage: String?

    var body: some View {
        ZStack {
            BrowserView()
                .accessibilityHidden(!downloader.showsBrowser)
                .allowsHitTesting(downloader.showsBrowser)
            LibraryView()
                .background(Color(.systemBackground))
                .opacity(downloader.showsBrowser ? 0 : 1)
                .accessibilityHidden(downloader.showsBrowser)
                .allowsHitTesting(!downloader.showsBrowser)
        }
        // Missing story details are filled in slowly while the app is open.
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { downloader.startDetails() }
        }
        // The Mac app can send a library file at any time while this app is open.
        .task(id: scenePhase) {
            while scenePhase == .active, !Task.isCancelled {
                if let result = library.importFromMac() { importMessage = result.summary }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .alert("Loaded from Your Mac", isPresented: Binding(
            get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })
        ) {} message: { Text(importMessage ?? "") }
    }
}

struct BrowserView: View {
    @Environment(Downloader.self) private var downloader

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { downloader.closeBrowser() } label: {
                    Image(systemName: "chevron.left")
                        .font(.title2.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Library")
                Text(message).font(.callout)
                Spacer()
                Group {
                    if downloader.isRunning {
                        if !isLoadingFavorites {
                            Button("Reload Chapter") { downloader.reloadChapter() }
                        }
                        Button("Stop", role: .destructive) { downloader.stop() }
                    } else {
                        Button("Load Favorites", systemImage: "heart") { downloader.loadFavorites() }
                    }
                }
                .buttonStyle(.bordered)
            }
            .padding()
            Divider()
            WebPage(webView: downloader.webView)
        }
        .background(Color(.systemBackground))
    }

    private var isLoadingFavorites: Bool {
        if case .favorites = downloader.phase { true } else { false }
    }

    private var message: String {
        if case .favorites(let page, let pages) = downloader.phase {
            let waiting = downloader.favoritesMessage.map { " \($0)" } ?? ""
            return "Loading favorites, page \(page) of \(pages). Pages load slowly on purpose.\(waiting)"
        }
        if !downloader.isRunning, let result = downloader.favoritesMessage { return result }
        if downloader.phase == .needsPerson {
            return "fanfiction.net needs you. Sign in or finish the check below, and the download will carry on. If you end up on another page, tap Reload Chapter."
        }
        return downloader.isRunning ? "Downloading…" : "Sign in, then tap ‹ to return to your library."
    }
}

/// fanfiction.net's own page, shown while it's asking the person something before the
/// Best of page can load.
struct BestOfWebSheet: View {
    @Environment(BestOfLibrary.self) private var bestOf

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("fanfiction.net needs you. This closes by itself once the stories appear.")
                    .font(.callout)
                Spacer()
                Button("Cancel", role: .cancel) { bestOf.cancel() }
                    .buttonStyle(.bordered)
            }
            .padding()
            Divider()
            WebPage(webView: bestOf.webView)
        }
        .interactiveDismissDisabled()
    }
}

struct WebPage: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
