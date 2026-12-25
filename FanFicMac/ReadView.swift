import AppKit
import SwiftUI

/// Which list the window shows.
enum LibraryPage: String, CaseIterable, Identifiable {
    case read, bestOf
    var id: String { rawValue }
    var title: String { self == .read ? "Read" : "Best of" }
}

/// How the Read list is sorted.
enum ReadSort: String, CaseIterable, Identifiable {
    case rating, title, length
    var id: String { rawValue }
    var label: String {
        switch self {
        case .rating: "Sort by Rating"
        case .title: "Sort by Title"
        case .length: "Sort by Length"
        }
    }
    var icon: String {
        switch self {
        case .rating: "star"
        case .title: "textformat.abc"
        case .length: "ruler"
        }
    }
}

/// The window's two pages. Read is the iPad's Read page: every story read, sorted and
/// searchable. Best of lists the site's most popular stories. A story opens on
/// fanfiction.net in the web browser.
struct ReadView: View {
    @Environment(MacLibrary.self) private var library
    @Environment(BestOfLibrary.self) private var bestOf
    @AppStorage("libraryPage") private var page = LibraryPage.read
    @AppStorage("bestOfList") private var bestOfList = BestOfList.allTime
    @State private var search = ""
    @State private var selection: Set<Int> = []
    @AppStorage("readSort") private var sort = ReadSort.rating
    /// The fewest stars a story needs to be listed; 0 lists every story, -1 only Not Good ones.
    @AppStorage("readMinimumStars") private var minimumStars = 0

    private var searchWords: [String] { search.split(separator: " ").map(String.init) }
    private var searchLink: StoryLink? { StoryLink(search) }
    private var isSearching: Bool { !searchWords.isEmpty }

    /// Sorted by rating (best first), title, or length (shortest first; unknown lengths
    /// last), with title breaking ties.
    private var shown: [Story] {
        let words = searchWords
        let link = searchLink
        return library.readStories.filter { story in
            if let link { return story.id == link.id }
            return story.passes(ratingFilter: minimumStars) && words.allSatisfy { word in
                [story.title, story.author, story.summary].contains { $0.localizedStandardContains(word) }
            }
        }.sorted { first, second in
            switch sort {
            case .rating:
                let (a, b) = (Rating.rank(first.rating), Rating.rank(second.rating))
                if a != b { return a < b }
            case .length:
                let (a, b) = (first.words ?? .max, second.words ?? .max)
                if a != b { return a < b }
            case .title: break
            }
            return first.title.localizedStandardCompare(second.title) == .orderedAscending
        }
    }

    /// Split under rating headings, or first letters in the Title sort. While searching,
    /// title matches come first, then stories matching only by author or summary.
    private var groups: [(title: String, stories: [Story])] {
        let stories = shown
        if isSearching {
            if searchLink != nil { return [("", stories)] }
            let words = searchWords
            let inTitle = stories.filter { story in words.allSatisfy { story.title.localizedStandardContains($0) } }
            let titleIDs = Set(inTitle.map(\.id))
            let elsewhere = stories.filter { !titleIDs.contains($0.id) }
            return [("", inTitle), ("Matching author or summary", elsewhere)].filter { !$0.stories.isEmpty }
        }
        switch sort {
        case .length:
            return [("", stories)]
        case .title:
            var groups: [(title: String, stories: [Story])] = []
            for story in stories {
                let letter = Self.indexLetter(story.title)
                if groups.last?.title == letter { groups[groups.count - 1].stories.append(story) }
                else { groups.append((letter, [story])) }
            }
            return groups
        case .rating:
            return ([Rating.three, .two, .one, nil, .notGood] as [Rating?]).compactMap { rating in
                let matching = stories.filter { $0.rating == rating }
                return matching.isEmpty ? nil : (rating?.label ?? "Unrated", matching)
            }
        }
    }

    private static func indexLetter(_ title: String) -> String {
        let first = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .uppercased().first { !$0.isWhitespace }
        guard let first, first.isASCII, first.isLetter else { return "#" }
        return String(first)
    }

    var body: some View {
        Group {
            switch page {
            case .read: readList
            case .bestOf: bestOfPage
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: page) { selection = [] }
        .onChange(of: bestOfList) { selection = [] }
        // No window title: the controls sit on the left, the story count in the middle,
        // and the search box in the top-right corner.
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem {
                Picker("Show", selection: $page) {
                    ForEach(LibraryPage.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Show Read or Best of")
            }
            if page == .read {
                ToolbarSpacer(.fixed)
                ToolbarItem {
                    Picker("Sort", selection: $sort) {
                        ForEach(ReadSort.allCases) { option in
                            sortIcon(option).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .help("Sort")
                }
                ToolbarItem {
                    Menu {
                        Picker("Filter by Rating", selection: $minimumStars) {
                            Text("All").tag(0)
                            Label("3 Stars", systemImage: "star.fill").tag(3)
                            Label("2 or 3 Stars", systemImage: "star.leadinghalf.filled").tag(2)
                            Label("1 to 3 Stars", systemImage: "star").tag(1)
                            Label { Text("Not good") } icon: { NotGoodStar.menuImage }.tag(Rating.notGood.rawValue)
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Text(filterLabel)
                    }
                    .fixedSize()
                    .help("Filter by rating")
                }
            }
            if page == .bestOf {
                ToolbarSpacer(.fixed)
                ToolbarItem {
                    Picker("Best of", selection: $bestOfList) {
                        ForEach(BestOfList.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            // The count is centred in the space between, as plain text on the bar
            // rather than in a glass bubble like a control.
            ToolbarSpacer(.flexible)
            if page == .read {
                ToolbarItem { storyCount }
                    .sharedBackgroundVisibility(.hidden)
                ToolbarSpacer(.flexible)
                ToolbarItem {
                    SearchField(text: $search, prompt: "Search")
                        .frame(width: 160)
                }
                ToolbarSpacer(.fixed)
            }
            if page == .bestOf {
                ToolbarItem {
                    Button {
                        bestOf.refresh(bestOfList)
                    } label: {
                        if bestOf.pageLoading(bestOfList) != nil {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(bestOf.pageLoading(bestOfList) != nil)
                    .help("Refresh \(bestOfList.title) from fanfiction.net")
                }
                ToolbarSpacer(.fixed)
            }
            ToolbarItem {
                Menu {
                    LibraryMenuItems(library: library)
                } label: {
                    if library.isSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label { Text("Sync from iPad") } icon: { Image(nsImage: Self.syncIcon) }
                    }
                }
                .fixedSize()
                .help("Sync, save or load your library")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { statusBar }
        .alert("Problem", isPresented: Binding(
            get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } })
        ) {} message: { Text(library.errorMessage ?? "") }
        .alert("Load", isPresented: Binding(
            get: { library.loadMessage != nil }, set: { if !$0 { library.loadMessage = nil } })
        ) {} message: { Text(library.loadMessage ?? "") }
    }

    private var readList: some View {
        List(selection: $selection) {
            ForEach(groups, id: \.title) { group in
                Section {
                    ForEach(group.stories) { StoryRow(story: $0).tag($0.id) }
                } header: {
                    groupHeader(group.title)
                }
            }
        }
        .contextMenu(forSelectionType: Int.self) { storyMenu($0) } primaryAction: { open($0) }
        .overlay { emptyState }
    }

    /// The chosen Best of list, in fanfiction.net's order, with the person's own ratings.
    private var bestOfStories: [Story] {
        let ratings = Dictionary(library.stories.map { ($0.id, $0.rating) }, uniquingKeysWith: { first, _ in first })
        return bestOf.stories(bestOfList).map { story in
            var story = story
            story.rating = ratings[story.id] ?? nil
            return story
        }
    }

    /// Which of the iPad's pages each story is on. One being re-read counts as being read.
    private var pageTags: [Int: String] {
        var tags: [Int: String] = [:]
        for story in library.stories { tags[story.id] = story.inDownloads ? "READING" : story.isRead ? "READ" : nil }
        return tags
    }

    private var bestOfPage: some View {
        let stories = bestOfStories
        let tags = pageTags
        return List(selection: $selection) {
            if !stories.isEmpty { bestOfProblem }
            ForEach(stories) {
                StoryRow(story: $0, isNotInterested: library.notInterested.contains($0.id), pageTag: tags[$0.id]).tag($0.id)
            }
            if !stories.isEmpty { bestOfProgress }
        }
        .id(bestOfList) // Each list starts at its top.
        .contextMenu(forSelectionType: Int.self) { storyMenu($0) } primaryAction: { open($0) }
        .overlay {
            if stories.isEmpty {
                if let problem = bestOf.failures[bestOfList] {
                    ContentUnavailableView {
                        Label("Couldn't Load Stories", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(problem)
                    } actions: {
                        Button("Try Again") { bestOf.loadIfNeeded(bestOfList) }
                    }
                } else {
                    ProgressView("Loading from fanfiction.net…")
                }
            }
        }
        .task(id: bestOfList) { bestOf.loadIfNeeded(bestOfList) }
        .sheet(isPresented: .constant(bestOf.needsPerson)) { BestOfWebSheet() }
    }

    /// Below the stories so far, while the list's other pages load.
    @ViewBuilder
    private var bestOfProgress: some View {
        if let page = bestOf.pageLoading(bestOfList) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading page \(page) of \(BestOfLibrary.pagesPerList)")
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .selectionDisabled()
        }
    }

    /// Above the stories, when the rest of the list or a refresh didn't load.
    @ViewBuilder
    private var bestOfProblem: some View {
        if let problem = bestOf.failures[bestOfList] {
            HStack(spacing: 8) {
                Text(problem).foregroundStyle(.secondary)
                Button("Try Again") { bestOf.loadIfNeeded(bestOfList) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .selectionDisabled()
        }
    }

    @ViewBuilder
    private func storyMenu(_ ids: Set<Int>) -> some View {
        if !ids.isEmpty {
            Button(ids.count == 1 ? "Open on fanfiction.net" : "Open \(ids.count) Stories on fanfiction.net") { open(ids) }
            Button(ids.count == 1 ? "Copy Link" : "Copy Links") { copyLinks(ids) }
        }
    }

    @ViewBuilder
    private func groupHeader(_ title: String) -> some View {
        if title.isEmpty {
            EmptyView()
        } else if sort == .rating && !isSearching {
            RatingIcon(rating: Rating.allCases.first { $0.label == title })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
        } else {
            Text(title)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if shown.isEmpty {
            if !search.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if library.readStories.isEmpty {
                ContentUnavailableView("No Stories Yet", systemImage: "ipad.and.arrow.forward",
                                       description: Text("Plug your iPad into this Mac with a cable, and your Read stories are copied from FanFic."))
            } else {
                ContentUnavailableView("No Stories with That Rating", systemImage: "star",
                                       description: Text("Choose All from the rating menu to see every story."))
            }
        }
    }

    /// The star is drawn a little smaller than the others, and title sort reads "abc".
    @ViewBuilder
    private func sortIcon(_ option: ReadSort) -> some View {
        switch option {
        case .rating:
            Image(nsImage: Self.smallStar).accessibilityLabel(option.label)
        case .title:
            Text("abc").accessibilityLabel(option.label)
        case .length:
            Image(systemName: option.icon).accessibilityLabel(option.label)
        }
    }

    /// The star outline drawn at a smaller point size than the other sort icons.
    private static let smallStar: NSImage = {
        let image = NSImage(systemSymbolName: "star", accessibilityDescription: "Sort by Rating")!
        return image.withSymbolConfiguration(.init(pointSize: 10, weight: .regular)) ?? image
    }()

    /// The sync button's icon, drawn smaller than a standard toolbar icon.
    private static let syncIcon: NSImage = {
        let image = NSImage(systemSymbolName: "ipad.and.arrow.forward", accessibilityDescription: "Sync from iPad")!
        return image.withSymbolConfiguration(.init(pointSize: 14, weight: .regular)) ?? image
    }()

    /// Short, so the filter button stays narrow: All, ★3, ★2+, ★1+ or Not good.
    private var filterLabel: String {
        switch minimumStars {
        case 0: "All"
        case 3: "★3"
        case Rating.notGood.rawValue: "Not good"
        default: "★\(minimumStars)+"
        }
    }

    private var storyCount: some View {
        Text(subtitle)
            .foregroundStyle(.secondary)
            .allowsHitTesting(false)
    }

    private var subtitle: String {
        let count = library.readStories.count
        return count == 1 ? "1 story" : "\(count) stories"
    }

    private var statusBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(library.connected == nil ? Color.secondary.opacity(0.4) : Color.green)
                .frame(width: 8, height: 8)
            Text(status)
            Spacer()
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var status: String {
        if library.isSending { return "Loading stories onto \(library.connected?.name ?? "iPad")…" }
        if library.isSyncing { return "Copying stories from \(library.connected?.name ?? "iPad")…" }
        var parts: [String] = []
        parts.append(library.connected.map { "\($0.name) is connected" } ?? "No iPad connected")
        if let date = library.lastSync {
            let when = date.formatted(.relative(presentation: .named))
            parts.append("last synced \(when)" + (library.lastSyncDevice.map { " from \($0)" } ?? ""))
        }
        return parts.joined(separator: " · ")
    }

    private func stories(_ ids: Set<Int>) -> [Story] {
        (page == .read ? library.readStories : bestOf.stories(bestOfList)).filter { ids.contains($0.id) }
    }

    private func open(_ ids: Set<Int>) {
        for story in stories(ids) { NSWorkspace.shared.open(story.link.url(chapter: 1)) }
    }

    private func copyLinks(_ ids: Set<Int>) {
        let links = stories(ids).map { $0.link.url(chapter: 1).absoluteString }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(links, forType: .string)
    }
}

struct StoryRow: View {
    let story: Story
    var isNotInterested = false
    /// Names the iPad page a Best of story is on: "READING" or "READ".
    var pageTag: String?

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(story.title).font(.title3.bold())
                    if pageTag != nil || story.isShort {
                        HStack(spacing: 5) {
                            if let pageTag { StoryTag(text: pageTag) }
                            if story.isShort { StoryTag(text: "SHORT", color: Color(white: 0.5)) }
                        }
                        .offset(y: -2)
                    }
                }
                if !story.author.isEmpty { Text("by \(story.author)").foregroundStyle(.secondary) }
                if !story.summary.isEmpty { Text(story.summary) }
                if !story.details.isEmpty {
                    Text(story.details).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let rating = story.rating {
                RatingIcon(rating: rating)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(rating.label)
            } else if isNotInterested {
                NotInterestedIcon().foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

/// The standard Mac search field, sized by its frame, so it can sit in the toolbar
/// to the left of the sync button.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = prompt
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        let text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSSearchField { text.wrappedValue = field.stringValue }
        }
        func searchFieldDidEndSearching(_ field: NSSearchField) { text.wrappedValue = "" }
    }
}
