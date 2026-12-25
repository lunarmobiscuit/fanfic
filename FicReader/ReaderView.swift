import SwiftUI
import WebKit

struct ReaderView: View {
    @Environment(Library.self) private var library
    let storyID: Int

    init(storyID: Int) { self.storyID = storyID }

    @State private var chapter: Int?
    @State private var showsChapters = false
    /// Clean mode shows only the text: no bars, no buttons, no status bar.
    @State private var isClean = false
    /// How far the page is pulled sideways while it follows a swipe in clean mode.
    @State private var slide: CGFloat = 0
    private var settings = TextSettings()
    /// Highlighted on the Reading page.
    @AppStorage("lastReadStory") private var lastReadStory = 0

    var body: some View {
        if let story = library.story(storyID) {
            let number = chapter ?? story.lastChapter
            content(story, number)
                .onAppear { lastReadStory = storyID }
                .navigationTitle(story.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(isClean ? .hidden : .visible, for: .navigationBar, .bottomBar)
                .statusBarHidden(isClean)
                .persistentSystemOverlays(isClean ? .hidden : .automatic)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Chapters", systemImage: "list.bullet") { showsChapters = true }
                            .popover(isPresented: $showsChapters) { chapterList(story, number) }
                        TextSettingsButton()
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button { open(number - 1) } label: {
                            Label("Previous", systemImage: "chevron.left").labelStyle(.titleAndIcon)
                        }
                        .disabled(number <= 1)
                        Spacer()
                        Text("Chapter \(number) of \(story.chapters.count)").font(.footnote)
                        Spacer()
                        Button { open(number + 1) } label: {
                            Label("Next", systemImage: "chevron.right").labelStyle(.titleAndIcon)
                        }
                        .disabled(number >= story.chapters.count)
                    }
                }
                .background(Color.white.ignoresSafeArea())
                .toolbarBackground(Color.white, for: .navigationBar, .bottomBar)
                .toolbarBackground(.visible, for: .navigationBar, .bottomBar)
        }
    }

    /// The chapter being read. In clean mode the chapters either side of it wait just
    /// off screen, so a swipe slides the next or previous chapter in beside this one.
    /// Each page keeps its identity by chapter number, so the one that slides in
    /// simply stays when the swipe finishes.
    private func content(_ story: Story, _ number: Int) -> some View {
        GeometryReader { screen in
            let width = screen.size.width
            let pages = isClean ? [number - 1, number, number + 1].filter { (1...story.chapters.count).contains($0) }
                                : [number]
            ZStack {
                ForEach(pages, id: \.self) { page in
                    chapterPage(story, page, current: page == number, width: width)
                        .frame(width: width, height: screen.size.height)
                        .offset(x: CGFloat(page - number) * width + slide)
                        .allowsHitTesting(page == number)
                }
            }
        }
    }

    /// One chapter's page. Only the current one responds to touch and records where you are.
    @ViewBuilder
    private func chapterPage(_ story: Story, _ number: Int, current: Bool, width: CGFloat) -> some View {
        if story.downloaded.contains(number), let html = library.html(story: storyID, chapter: number) {
            ChapterPageView(html: heading(story, number) + html, css: css,
                            start: current && number == story.lastChapter ? story.lastPosition : 0,
                            isClean: isClean,
                            onTap: { if current { tapped(at: $0, story, number) } },
                            onDrag: { if current { dragged($0, story, number) } },
                            onPinch: { if current { pinched() } }) { position in
                if current { library.setPosition(story: storyID, chapter: number, position: position) }
            }
        } else {
            GeometryReader { page in
                ContentUnavailableView("Not Downloaded Yet", systemImage: "arrow.down.circle",
                                       description: Text("Chapter \(number) will appear here once it has downloaded."))
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .global) { point in
                        let screen = page.frame(in: .global)
                        tapped(at: CGPoint(x: (point.x - screen.minX) / screen.width,
                                           y: (point.y - screen.minY) / screen.height), story, number)
                    }
                    .gesture(DragGesture(minimumDistance: 20, coordinateSpace: .global)
                        .onChanged { drag in
                            dragged(PageDrag(across: drag.translation.width, speed: drag.velocity.width,
                                             width: width, ended: false), story, number)
                        }
                        .onEnded { drag in
                            dragged(PageDrag(across: drag.translation.width, speed: drag.velocity.width,
                                             width: width, ended: true), story, number)
                        })
                    .simultaneousGesture(MagnifyGesture().onEnded { pinch in
                        if abs(pinch.magnification - 1) > 0.15 { pinched() }
                    })
            }
            .background(Color.white)
        }
    }

    /// A tap on the page, as a fraction of the screen's width and height.
    /// Outside clean mode, any tap switches to clean mode. In clean mode only the
    /// bottom eighth of the screen responds: its left and right eighths go back
    /// or forward a chapter, and the part between them brings the controls back.
    /// Taps anywhere else in clean mode are ignored, so reading isn't interrupted.
    private func tapped(at point: CGPoint, _ story: Story, _ number: Int) {
        guard isClean else {
            isClean = true
            return
        }
        let corner = 1.0 / 8
        guard point.y >= 1 - corner else { return }
        if point.x <= corner {
            if number > 1 { open(number - 1) }
        } else if point.x >= 1 - corner {
            if number < story.chapters.count { open(number + 1) }
        } else {
            isClean = false
        }
    }

    /// In clean mode the page follows a sideways swipe, with the next chapter coming
    /// in from the right or the previous one from the left. Let go far or fast enough
    /// and the swipe finishes on that chapter; otherwise the page springs back. With no
    /// chapter on that side, the page only gives a little.
    private func dragged(_ drag: PageDrag, _ story: Story, _ number: Int) {
        guard isClean else { return }
        let target = drag.across < 0 ? number + 1 : number - 1
        let exists = (1...story.chapters.count).contains(target)
        guard drag.ended else {
            slide = exists ? drag.across : drag.across / 3
            return
        }
        let far = abs(drag.across) > drag.width / 4 || abs(drag.speed) > 600
        let sameWay = drag.across * drag.speed >= 0
        if exists, far, sameWay {
            withAnimation(.easeOut(duration: 0.25)) {
                slide = drag.across < 0 ? -drag.width : drag.width
            } completion: {
                // The incoming page is already in place, so switching chapters and
                // resetting the slide together leaves it exactly where it is.
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) {
                    open(target)
                    slide = 0
                }
            }
        } else {
            withAnimation(.spring(duration: 0.3)) { slide = 0 }
        }
    }

    /// A two-finger pinch brings the controls back from clean mode.
    private func pinched() {
        guard isClean else { return }
        withAnimation(.easeOut(duration: 0.2)) { isClean = false }
    }

    /// The title block at the top of the page, as in Safari's Reader.
    private func heading(_ story: Story, _ number: Int) -> String {
        let chapter = story.chapters.first { $0.number == number }?.title ?? story.title
        return """
            <header><h1>\(escaped(chapter))</h1>
            <div class="byline">\(escaped(story.title)) by \(escaped(story.author))</div></header>
            """
    }

    private func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private func open(_ number: Int) {
        chapter = number
        showsChapters = false
        if library.story(storyID)?.downloaded.contains(number) == true {
            library.setPosition(story: storyID, chapter: number, position: 0)
        }
    }

    private func chapterList(_ story: Story, _ number: Int) -> some View {
        ScrollViewReader { proxy in
            List(story.chapters) { item in
                Button { open(item.number) } label: {
                    HStack {
                        Text("\(item.number). \(item.title)")
                        Spacer()
                        if item.number == number { Image(systemName: "checkmark") }
                    }
                }
                .disabled(!story.downloaded.contains(item.number))
            }
            .onAppear { proxy.scrollTo(number, anchor: .center) }
        }
        .frame(minWidth: 380, minHeight: 520)
    }

    /// The half screen of blank space at the end (50vh) lets the last lines scroll up to the
    /// middle of the screen. Coordinator.blankSpace leaves it out of the reading place.
    private var css: String {
        """
        html { background: #fff; color: #000; -webkit-text-size-adjust: none; }
        body { font: \(settings.size)px/1.6 \(settings.font.css);
               max-width: 38em; margin: 0 auto; padding: 32px 28px 50vh; overflow-wrap: break-word; }
        header { border-bottom: 1px solid rgba(128, 128, 128, .4); margin: 0 0 1.8em; padding: 0 0 1.2em; }
        header h1 { font-size: 1.8em; line-height: 1.2; margin: 0 0 .4em; }
        p { margin: 0 0 1em; }
        hr { border: 0; border-top: 1px solid currentColor; opacity: .3; margin: 2em 0; }
        """
    }
}

/// A sideways swipe on the page: how far and how fast it has moved, in points,
/// the page's width, and whether the finger has lifted.
struct PageDrag {
    let across: CGFloat
    let speed: CGFloat
    let width: CGFloat
    let ended: Bool
}

/// Shows one saved chapter. Scripts and network access are both turned off.
struct ChapterPageView: UIViewRepresentable {
    let html: String
    let css: String
    let start: Double
    /// When this changes the page grows or shrinks; the text is kept where it was on screen.
    let isClean: Bool
    /// Called on a tap that isn't a scroll, with its place as a fraction of the screen.
    let onTap: (CGPoint) -> Void
    /// Called as a sideways swipe moves and when it ends.
    let onDrag: (PageDrag) -> Void
    /// Called once when two fingers pinch in or out.
    let onPinch: () -> Void
    let onMove: (Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(html: html, css: css, position: start, onTap: onTap, onDrag: onDrag, onPinch: onPinch, onMove: onMove)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.navigationDelegate = context.coordinator
        view.scrollView.delegate = context.coordinator
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        let pan = UIPanGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.panned(_:)))
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        // Pinching switches modes instead of zooming the text.
        view.scrollView.pinchGestureRecognizer?.isEnabled = false
        let pinch = UIPinchGestureRecognizer(target: context.coordinator,
                                             action: #selector(Coordinator.pinched(_:)))
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pinch)
        context.coordinator.load(view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onMove = onMove
        context.coordinator.onTap = onTap
        context.coordinator.onDrag = onDrag
        context.coordinator.onPinch = onPinch
        context.coordinator.hold(view, isClean: isClean)
        context.coordinator.apply(css, to: view)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, UIScrollViewDelegate,
                                   UIGestureRecognizerDelegate {
        var onTap: (CGPoint) -> Void
        var onDrag: (PageDrag) -> Void
        var onPinch: () -> Void
        private var pinchHandled = false
        var onMove: (Double) -> Void
        private let html: String
        private var css: String
        private var position: Double
        private var isLoaded = false

        init(html: String, css: String, position: Double, onTap: @escaping (CGPoint) -> Void,
             onDrag: @escaping (PageDrag) -> Void, onPinch: @escaping () -> Void, onMove: @escaping (Double) -> Void) {
            self.html = html
            self.css = css
            self.position = position
            self.onTap = onTap
            self.onDrag = onDrag
            self.onPinch = onPinch
            self.onMove = onMove
        }

        /// A sideways drag in clean mode. Measured against the window, since the page
        /// itself moves with the finger. Vertical scrolling pauses until it ends.
        @objc func panned(_ pan: UIPanGestureRecognizer) {
            guard let window = pan.view?.window else { return }
            let scrollView = (pan.view as? WKWebView)?.scrollView
            if pan.state == .began { scrollView?.isScrollEnabled = false }
            let ended = [.ended, .cancelled, .failed].contains(pan.state)
            if ended { scrollView?.isScrollEnabled = true }
            onDrag(PageDrag(across: pan.translation(in: window).x, speed: pan.velocity(in: window).x,
                            width: window.bounds.width, ended: ended))
        }

        /// Fires once per pinch, as soon as the fingers have moved clearly together or apart.
        @objc func pinched(_ pinch: UIPinchGestureRecognizer) {
            if pinch.state == .began { pinchHandled = false }
            guard pinch.state == .changed, !pinchHandled, abs(pinch.scale - 1) > 0.15 else { return }
            pinchHandled = true
            onPinch()
        }

        /// The sideways drag only starts in clean mode, and only when mostly sideways.
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return isClean == true && abs(velocity.x) > abs(velocity.y) * 1.5
        }

        private var isClean: Bool?

        /// Keeps the text still on screen while the bars come and go: notes where
        /// the page's top sits on screen now, and scrolls to put it back there
        /// once the view has been resized.
        func hold(_ view: WKWebView, isClean: Bool) {
            defer { self.isClean = isClean }
            guard let was = self.isClean, was != isClean else { return }
            let scrollView = view.scrollView
            let pageTop = view.convert(CGPoint.zero, to: nil).y - scrollView.contentOffset.y
            DispatchQueue.main.async {
                view.layoutIfNeeded()
                let lowest = -scrollView.adjustedContentInset.top
                let highest = max(lowest, scrollView.contentSize.height - scrollView.bounds.height
                                          + scrollView.adjustedContentInset.bottom)
                let offset = view.convert(CGPoint.zero, to: nil).y - pageTop
                scrollView.contentOffset.y = min(max(offset, lowest), highest)
            }
        }

        @objc func tapped(_ tap: UITapGestureRecognizer) {
            guard let window = tap.view?.window else { return }
            // A tap that stops a moving page shouldn't also switch modes.
            if let scrollView = (tap.view as? WKWebView)?.scrollView, scrollView.isDecelerating { return }
            let point = tap.location(in: window)
            let size = window.bounds.size
            onTap(CGPoint(x: point.x / size.width, y: point.y / size.height))
        }

        /// Lets the page keep its own gestures (text selection and the like) as well.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func apply(_ css: String, to view: WKWebView) {
            guard css != self.css else { return }
            self.css = css
            if isLoaded { restyle(view) }
        }

        /// Shows the chapter. Its place in the text is restored once it has loaded.
        func load(_ view: WKWebView) {
            isLoaded = false
            view.loadHTMLString("""
                <!DOCTYPE html><html><head><meta charset="utf-8">
                <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
                <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
                <style id="look">\(css)</style></head><body>\(html)</body></html>
                """, baseURL: nil)
        }

        /// iOS may shut down the process that draws the page while the iPad sleeps, to free
        /// memory. That leaves the page blank, so load it again at the same place.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load(webView) }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            restyle(webView)
        }

        /// How much of the half screen at the end of a chapter the reading place leaves out. It
        /// is a fraction of the page as if that ended in a 96-point margin, as it once did, so
        /// places saved before the blank space was added still match the text.
        private static func blankSpace(screen height: Double) -> Double { max(height / 2 - 96, 0) }

        /// Applies the current look and returns to the same place in the text.
        private func restyle(_ view: WKWebView) {
            view.callAsyncJavaScript("""
                document.getElementById('look').textContent = css;
                const page = document.documentElement;
                window.scrollTo(0, position * Math.max(page.scrollHeight - window.innerHeight - blank, 0));
                """, arguments: ["css": css, "position": position,
                                 "blank": Self.blankSpace(screen: view.scrollView.bounds.height)],
                                     in: nil, in: .defaultClient)
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { record(scrollView) }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) {
            if !willDecelerate { record(scrollView) }
        }
        func scrollViewDidScrollToTop(_ scrollView: UIScrollView) { record(scrollView) }

        private func record(_ scrollView: UIScrollView) {
            let distance = scrollView.contentSize.height - scrollView.bounds.height
                - Self.blankSpace(screen: scrollView.bounds.height)
            guard isLoaded, distance > 0 else { return }
            position = min(max(scrollView.contentOffset.y / distance, 0), 1)
            onMove(position)
        }
    }
}
