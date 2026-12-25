import Observation
import UIKit
import WebKit

/// Downloads stories one chapter at a time through an ordinary web view.
/// Sign-in pages and human checks are left for the person to complete.
@MainActor @Observable
final class Downloader: NSObject {
    enum Phase: Equatable {
        case idle
        case loading(chapter: Int)
        /// Reading a story's first page again for new chapters and fresh details.
        case checking
        case pausing(next: Int)
        case needsPerson
        case favorites(page: Int, of: Int)
        /// Quietly reading the first page of stories that lack details, between downloads.
        case details(left: Int)
        case failed(String)
    }

    /// The outcome of the last Load Favorites, shown on the sign-in page.
    private(set) var favoritesMessage: String?
    /// What the last Update found, shown in the library until dismissed.
    var updateMessage: String?
    /// Stories waiting to be checked for new chapters.
    @ObservationIgnored private var updating = Set<Int>()

    private(set) var phase = Phase.idle
    private(set) var queue: [StoryLink] = []
    /// Whether the web page is in front of the library.
    var showsBrowser = false

    /// Made on first use rather than in init: the downloader is created as the
    /// app starts, before iOS has set up touch handling, and a web view made
    /// that early crashes the app as soon as anyone taps in it.
    @ObservationIgnored lazy var webView: WKWebView = {
        let view = WKWebView(frame: .zero) // Uses the persistent cookie store, so sign-in lasts.
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        return view
    }()
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let script: String
    @ObservationIgnored private let favoritesScript: String
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var pageError: String?

    var current: StoryLink? { queue.first }
    var isRunning: Bool {
        switch phase {
        case .idle, .failed, .details: false
        default: true
        }
    }
    var isFetchingDetails: Bool {
        if case .details = phase { true } else { false }
    }
    /// Stories whose page couldn't be read this session, so they aren't tried again and again.
    @ObservationIgnored private var detailsFailed = Set<Int>()

    init(library: Library) {
        self.library = library
        let url = Bundle.main.url(forResource: "extract", withExtension: "js")!
        script = try! String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let favorites = Bundle.main.url(forResource: "favorites", withExtension: "js")!
        favoritesScript = try! String(contentsOf: favorites, encoding: .utf8)
        super.init()
    }

    /// Queues a story. Stories download one after another, in the order they were added.
    /// `known` is what a Best of list says about a story that's new to the library.
    func add(_ link: StoryLink, known: Story? = nil) {
        library.addToDownloads(link, known: known) // A story from the Read page is listed on both.
        if !queue.contains(where: { $0.id == link.id }) { queue.append(link) }
        start()
    }

    /// Checks a story for new chapters: reads its first page again, refreshes its
    /// summary, details and chapter list, then downloads anything new.
    func update(_ link: StoryLink) {
        updating.insert(link.id)
        add(link)
    }

    func start() {
        guard !isRunning, let first = queue.first else { startDetails(); return }
        pauseDetails()
        phase = .loading(chapter: library.story(first.id)?.nextMissingChapter ?? 1)
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task { await run() }
    }

    /// Stops everything. Chapters already saved stay saved.
    func stop() {
        pauseDetails()
        task?.cancel()
        task = nil
        webView.stopLoading()
        queue = []
        updating = []
        phase = .idle
        showsBrowser = false
        UIApplication.shared.isIdleTimerDisabled = false
        startDetails()
    }

    /// Drops one story from the queue, then carries on with any others.
    func remove(_ id: Int) {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        guard index == 0 else { queue.remove(at: index); return }
        let others = Array(queue.dropFirst())
        stop()
        queue = others
        start()
    }

    func openSignIn() {
        guard !isRunning else { return }
        pauseDetails() // The sign-in page needs the web view.
        favoritesMessage = nil
        webView.load(URLRequest(url: URL(string: "https://www.fanfiction.net/login.php")!))
        showsBrowser = true
    }

    /// Back to the library from the web page. Fetching details carries on.
    func closeBrowser() {
        showsBrowser = false
        if !isRunning { startDetails() }
    }

    /// Loads the current chapter again, for instance after signing in.
    func reloadChapter() {
        guard let link = current else { return }
        let chapter = library.story(link.id)?.nextMissingChapter ?? 1
        webView.load(URLRequest(url: link.url(chapter: chapter)))
    }

    private func run() async {
        do {
            while let link = queue.first {
                if updating.contains(link.id) { try await checkForChapters(link) }
                while let chapter = nextChapter(of: link) {
                    try await pace(before: chapter)
                    let page = try await fetch(link, chapter: chapter)
                    try library.save(page, chapter: chapter, link: link)
                }
                queue.removeFirst()
            }
            phase = .idle
        } catch {
            if Task.isCancelled { return } // stop() has already reset everything.
            phase = .failed(error.localizedDescription)
        }
        showsBrowser = false
        UIApplication.shared.isIdleTimerDisabled = false
        if phase == .idle { startDetails() }
    }

    // MARK: Story details

    @ObservationIgnored private var detailsTask: Task<Void, Never>?

    private var storiesNeedingDetails: [Story] {
        library.stories.filter { $0.lacksDetails && !detailsFailed.contains($0.id) }
    }

    /// Starts filling in missing details, one story page at a time at the same
    /// slow pace as downloads, whenever nothing else needs the web view.
    func startDetails() {
        guard phase == .idle, !showsBrowser, detailsTask == nil else { return }
        let left = storiesNeedingDetails.count
        guard left > 0 else { return }
        phase = .details(left: left)
        detailsTask = Task { await runDetails() }
    }

    /// Stops fetching details so a download, sign-in or favorites load can use the web view.
    private func pauseDetails() {
        guard let detailsTask else { return }
        detailsTask.cancel()
        self.detailsTask = nil
        webView.stopLoading()
        if isFetchingDetails { phase = .idle }
    }

    private func runDetails() async {
        var failuresInARow = 0
        while let story = storiesNeedingDetails.first, !Task.isCancelled {
            phase = .details(left: storiesNeedingDetails.count)
            do {
                try await waitForTurn()
                if let page = try await fetchDetails(story.link) {
                    library.updateDetails(story.id, from: page)
                    // A page without a word count isn't read again and again.
                    if library.story(story.id)?.lacksDetails == true { detailsFailed.insert(story.id) }
                    failuresInARow = 0
                } else {
                    detailsFailed.insert(story.id)
                    failuresInARow += 1
                }
            } catch {
                if Task.isCancelled { return } // pauseDetails() has reset the phase.
                detailsFailed.insert(story.id)
                failuresInARow += 1
            }
            // Several failures in a row usually means no connection or a human
            // check. Try again later, the next time the app comes to the front.
            if failuresInARow >= 3 {
                detailsFailed.removeAll()
                break
            }
        }
        guard !Task.isCancelled else { return } // pauseDetails() has already reset things.
        detailsTask = nil
        if isFetchingDetails { phase = .idle }
    }

    /// Reads a story's first page for its details. Nil if the page never showed
    /// the story, for instance a removed story or a human check: unlike a
    /// download, this never brings the page forward to ask for help.
    private func fetchDetails(_ link: StoryLink) async throws -> ChapterPage? {
        pageError = nil
        webView.load(URLRequest(url: link.url(chapter: 1)))
        for _ in 0..<30 {
            try await Task.sleep(for: .seconds(1))
            if let pageError { throw DownloadError(message: pageError) }
            let result = try? await webView.evaluateJavaScript("\(script)(\(link.id), 1)")
            try Task.checkCancellation()
            if let json = result as? String {
                return try JSONDecoder().decode(ChapterPage.self, from: Data(json.utf8))
            }
        }
        return nil
    }

    private func checkForChapters(_ link: StoryLink) async throws {
        try await waitForTurn()
        let before = library.story(link.id)?.chapters.count ?? 0
        let page = try await fetch(link, chapter: 1, showing: .checking)
        library.updateDetails(link.id, from: page)
        if library.story(link.id)?.downloaded.contains(1) == false {
            try library.save(page, chapter: 1, link: link)
        }
        updating.remove(link.id)
        let story = library.story(link.id)
        let title = story?.title ?? "This story"
        let added = (story?.chapters.count ?? 0) - before
        updateMessage = added > 0
            ? "“\(title)” has \(added) new chapter\(added == 1 ? "" : "s"). Downloading now."
            : "“\(title)” has no new chapters. Its details are up to date."
    }

    private func nextChapter(of link: StoryLink) -> Int? {
        // A favorite that was never downloaded has no chapter list yet.
        guard let story = library.story(link.id), !story.chapters.isEmpty else { return 1 }
        return story.nextMissingChapter
    }

    private func pace(before chapter: Int) async throws {
        if RequestPace.nextRequestAt > Date() { phase = .pausing(next: chapter) }
        try await waitForTurn()
    }

    /// Waits until enough time has passed since the last page fanfiction.net served.
    private func waitForTurn() async throws {
        // The Best of page may load a page meanwhile, so look again after each wait.
        while case let delay = RequestPace.nextRequestAt.timeIntervalSinceNow, delay > 0 {
            try await Task.sleep(for: .seconds(delay))
        }
        RequestPace.noteRequest()
    }

    /// Reads every page of the signed-in person's favorite stories on fanfiction.net,
    /// following the page links at the bottom, and puts them on the Read page.
    func loadFavorites() {
        guard !isRunning else { return }
        pauseDetails()
        favoritesMessage = nil
        phase = .favorites(page: 1, of: 1)
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task { await runFavorites() }
    }

    private func runFavorites() async {
        var found: [FavoriteStory] = []
        var ids = Set<Int>()
        var address: URL? = URL(string: "https://www.fanfiction.net/favorites/story.php")
        var visited = Set<URL>()
        var pages = 1
        do {
            while let url = address, visited.insert(url).inserted {
                phase = .favorites(page: visited.count, of: max(pages, visited.count))
                try await waitForTurn()
                guard let page = try await favoritesPage(url, first: visited.count == 1) else {
                    favoritesMessage = "Sign in first, then tap Load Favorites again."
                    break
                }
                for story in page.stories where ids.insert(story.id).inserted { found.append(story) }
                pages = max(pages, page.pages)
                let next = page.next ?? page.numbered[String(visited.count + 1)]
                address = next.flatMap { URL(string: $0) }
            }
            if favoritesMessage == nil {
                let added = library.addRead(found)
                favoritesMessage = found.isEmpty
                    ? "No favorite stories were found on that page."
                    : "Found \(found.count) favorites. \(added) new on your Read page."
            }
        } catch {
            if Task.isCancelled { return } // stop() has already reset everything.
            favoritesMessage = error.localizedDescription
        }
        phase = .idle
        UIApplication.shared.isIdleTimerDisabled = false
        start() // Carry on with any downloads added meanwhile.
    }

    /// Loads one favorites page and reads it. Nil means fanfiction.net wants a sign-in.
    private func favoritesPage(_ url: URL, first: Bool) async throws -> FavoritesPage? {
        pageError = nil
        webView.load(URLRequest(url: url))
        var seconds = 0
        while true {
            try await Task.sleep(for: .seconds(1))
            seconds += 1
            if let pageError { throw DownloadError(message: pageError) }
            guard !webView.isLoading,
                  let json = try? await webView.evaluateJavaScript(favoritesScript) as? String,
                  let page = try? JSONDecoder().decode(FavoritesPage.self, from: Data(json.utf8))
            else { continue }
            try Task.checkCancellation()
            if page.signedOut { return nil }
            if page.ready {
                if first { await keepCopy() }
                return page
            }
            if seconds == 20 {
                favoritesMessage = "Still waiting for the favorites page. If fanfiction.net is asking you something, answer it below."
            }
        }
    }

    /// Saves the first favorites page in the app's files, so a page layout this
    /// app doesn't understand can be looked at later. It never leaves the iPad.
    private func keepCopy() async {
        guard let html = try? await webView.evaluateJavaScript("document.documentElement.outerHTML") as? String
        else { return }
        try? html.write(to: URL.documentsDirectory.appending(path: "favorites-page.html"),
                        atomically: true, encoding: .utf8)
    }

    private func fetch(_ link: StoryLink, chapter: Int, showing: Phase? = nil) async throws -> ChapterPage {
        phase = showing ?? .loading(chapter: chapter)
        pageError = nil
        webView.load(URLRequest(url: link.url(chapter: chapter)))
        var idleSeconds = 0
        while true {
            try await Task.sleep(for: .seconds(1))
            if let pageError { throw DownloadError(message: pageError) }
            let result = try? await webView.evaluateJavaScript("\(script)(\(link.id), \(chapter))")
            try Task.checkCancellation()
            if let json = result as? String {
                if phase == .needsPerson { showsBrowser = false }
                return try JSONDecoder().decode(ChapterPage.self, from: Data(json.utf8))
            }
            idleSeconds = webView.isLoading ? 0 : idleSeconds + 1
            if idleSeconds == 5, phase != .needsPerson {
                phase = .needsPerson
                showsBrowser = true
            }
        }
    }
}

struct DownloadError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

extension Downloader: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame,
           (navigationResponse.response as? HTTPURLResponse)?.statusCode == 429 {
            pageError = "fanfiction.net asked the app to slow down. Wait a while before you resume."
        }
        decisionHandler(.allow)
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

    /// Links that want a new window open in the same one.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(navigationAction.request)
        return nil
    }
}
