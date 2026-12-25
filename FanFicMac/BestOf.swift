import Observation
import SwiftUI
import WebKit

/// The lists on the Best of page, each a filter on fanfiction.net's Harry Potter stories.
enum BestOfList: String, CaseIterable, Identifiable {
    case allTime, lastYear, shorts
    var id: String { rawValue }
    var title: String {
        switch self {
        case .allTime: "All Time"
        case .lastYear: "Last Year"
        case .shorts: "Shorts"
        }
    }

    /// The page the site's own Filters form leads to. Every list is
    /// Sort: Favorites (srt=4), Rating: All (r=10), Status: Complete (s=2).
    func address(page: Int) -> URL {
        let filter = switch self {
        case .allTime: "&srt=4&r=10&s=2"
        case .lastYear: "&srt=4&r=10&t=5&s=2" // Updated within 1 Year
        case .shorts: "&srt=4&r=10&len=51&s=2" // < 5K words
        }
        return URL(string: "https://www.fanfiction.net/book/Harry-Potter/?" + filter
                   + (page > 1 ? "&p=\(page)" : ""))!
    }
}

/// Reads the first five pages of each Best of list from fanfiction.net through an ordinary
/// web view. Each page is saved as it arrives, and the saved list is used from then on,
/// until the person refreshes it. Human checks are left for the person to complete.
@MainActor @Observable
final class BestOfLibrary: NSObject {
    nonisolated static let pagesPerList = 5

    private struct Saved: Codable {
        var loadedAt = Date()
        var pages = 0
        var stories: [FavoriteStory] = []
        var isRecent: Bool { Date().timeIntervalSince(loadedAt) < 24 * 60 * 60 }
        var isComplete: Bool { pages >= BestOfLibrary.pagesPerList }
    }

    private var saved: [BestOfList: Saved] = [:]
    /// Lists being read, page by page. One replaces the saved copy once it has as many pages.
    private var drafts: [BestOfList: Saved] = [:]
    /// Lists still to finish. The one on screen goes first.
    private var queue: [BestOfList] = []
    private(set) var failures: [BestOfList: String] = [:]
    /// Shows the web page, when fanfiction.net is asking the person something.
    private(set) var needsPerson = false

    /// fanfiction.net's terms only allow readers that request pages no faster than a
    /// person could. Please don't shorten this.
    private let secondsBetweenPages = 10.0...16.0
    @ObservationIgnored private var nextRequestAt = Date.distantPast

    /// Made on first use, not as the app starts.
    @ObservationIgnored lazy var webView: WKWebView = {
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 900, height: 700))
        view.navigationDelegate = self
        return view
    }()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var pageError: String?
    /// Whether the page asked for has replaced the one before it in the web view.
    @ObservationIgnored private var pageArrived = false
    @ObservationIgnored private let script: String
    @ObservationIgnored private let folder = URL.applicationSupportDirectory.appending(path: "FanFic/BestOf")

    override init() {
        let url = Bundle.main.url(forResource: "bestof", withExtension: "js")!
        script = try! String(contentsOf: url, encoding: .utf8)
        super.init()
        for list in BestOfList.allCases {
            if let data = try? Data(contentsOf: file(list)) {
                saved[list] = try? JSONDecoder().decode(Saved.self, from: data)
            }
        }
    }

    /// The list's stories, most popular first.
    func stories(_ list: BestOfList) -> [Story] {
        (saved[list]?.stories ?? []).map {
            Story(id: $0.id, slug: $0.slug, title: $0.title, author: $0.author,
                  summary: $0.summary, details: $0.details, chapters: [])
        }
    }

    /// The page being loaded or waited for, while the list is incomplete.
    func pageLoading(_ list: BestOfList) -> Int? {
        queue.contains(list) ? (drafts[list]?.pages ?? 0) + 1 : nil
    }

    /// Loads a list, or the rest of it, unless all of it is saved. A refresh that was
    /// interrupted carries on.
    func loadIfNeeded(_ list: BestOfList) {
        if drafts[list] == nil, saved[list]?.isComplete == true { return }
        // Pages read days apart wouldn't fit together, so an old part of a list starts again.
        if drafts[list]?.isRecent != true {
            let copy = saved[list]
            drafts[list] = copy?.isRecent == true && copy?.isComplete == false ? copy : Saved()
        }
        load(list)
    }

    /// Reads a list again from its first page. The saved list stays until the new one is complete.
    func refresh(_ list: BestOfList) {
        guard pageLoading(list) == nil else { return }
        drafts[list] = Saved()
        load(list)
    }

    /// Puts a list first in the queue. One already being loaded steps aside after its
    /// current page, and finishes later.
    private func load(_ list: BestOfList) {
        failures[list] = nil
        queue.removeAll { $0 == list }
        queue.insert(list, at: 0)
        if task == nil { task = Task { await run() } }
    }

    private func run() async {
        while let list = queue.first, var draft = drafts[list] {
            do {
                // A list's first page loads as soon as the person opens it; later pages wait.
                if draft.pages > 0, nextRequestAt > Date() {
                    try await Task.sleep(for: .seconds(0.5))
                    continue // The person may have chosen another list meanwhile.
                }
                nextRequestAt = Date().addingTimeInterval(.random(in: secondsBetweenPages))
                let found = try await read(list.address(page: draft.pages + 1))
                needsPerson = false
                // A story can move to the next page between requests.
                let known = Set(draft.stories.map(\.id))
                draft.stories += found.filter { !known.contains($0.id) }
                draft.pages += 1
                drafts[list] = draft
                if draft.pages >= saved[list]?.pages ?? 0 {
                    saved[list] = draft
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try JSONEncoder().encode(draft).write(to: file(list), options: .atomic)
                }
                if draft.isComplete {
                    drafts[list] = nil
                    queue.removeAll { $0 == list }
                }
            } catch {
                if Task.isCancelled { return } // cancel() has already reset everything.
                stop(because: error.localizedDescription)
            }
        }
        task = nil
    }

    /// Gives up on the page being loaded, from the web page's Cancel button.
    func cancel() {
        task?.cancel()
        task = nil
        webView.stopLoading()
        stop(because: "Loading was cancelled.")
    }

    /// Pages already read are kept, and Try Again carries on after them.
    private func stop(because problem: String) {
        for list in queue { failures[list] = problem }
        queue = []
        needsPerson = false
    }

    private func read(_ address: URL) async throws -> [FavoriteStory] {
        pageError = nil
        pageArrived = false
        webView.load(URLRequest(url: address))
        var seconds = 0
        while true {
            try await Task.sleep(for: .seconds(1))
            seconds += 1
            if let pageError { throw LoadError(message: pageError) }
            let result = pageArrived ? try? await webView.evaluateJavaScript(script) : nil
            try Task.checkCancellation()
            if let json = result as? String {
                return try JSONDecoder().decode([FavoriteStory].self, from: Data(json.utf8))
            }
            // No stories after a while usually means a human check.
            if seconds == 12 { needsPerson = true }
        }
    }

    private func file(_ list: BestOfList) -> URL { folder.appending(path: "\(list.rawValue).json") }

    private struct LoadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}

extension BestOfLibrary: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame,
           (navigationResponse.response as? HTTPURLResponse)?.statusCode == 429 {
            pageError = "fanfiction.net asked the app to slow down. Wait a while before you try again."
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        pageArrived = true
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageError = "The web page stopped unexpectedly."
    }

    private func report(_ error: Error) {
        // Cancelled loads happen whenever one page replaces another.
        let error = error as NSError
        guard error.domain == NSURLErrorDomain, error.code != NSURLErrorCancelled else { return }
        pageError = error.localizedDescription
    }
}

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
