import SwiftUI
import WebKit

/// fanfiction.net's own page, shown while it's asking the person something.
struct BestOfWebSheet: View {
    @Environment(BestOfLibrary.self) private var bestOf

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("fanfiction.net needs you. This closes by itself once the stories appear.")
                Spacer()
                Button("Cancel", role: .cancel) { bestOf.cancel() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
            WebPage(view: bestOf.webView)
        }
        .frame(width: 900, height: 700)
        .interactiveDismissDisabled()
    }

    private struct WebPage: NSViewRepresentable {
        let view: WKWebView
        func makeNSView(context: Context) -> WKWebView { view }
        func updateNSView(_ view: WKWebView, context: Context) {}
    }
}
