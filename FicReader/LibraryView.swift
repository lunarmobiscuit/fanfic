import SwiftUI

/// Which list the library shows.
enum LibraryPage: String, CaseIterable, Identifiable {
    case downloaded, read
    var id: String { rawValue }
    /// The downloaded page is titled Reading: the stories in progress.
    var title: String { self == .read ? "Read" : "Reading" }
}

/// How the Read page is sorted.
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

/// Asking for a rating, either on its own or while marking a story read.
private struct RatingRequest: Identifiable {
    let story: Story
    let finishing: Bool
    var id: Int { story.id }
}

struct LibraryView: View {
    @Environment(Library.self) private var library
    @Environment(Downloader.self) private var downloader
    @AppStorage("libraryPage") private var page = LibraryPage.downloaded
    @State private var isAdding = false
    @State private var editMode = EditMode.inactive
    @State private var storyToDelete: Story?
    @State private var ratingRequest: RatingRequest?
    @State private var browsing: Story?
    /// Filters the Read page by title, author or summary.
    @State private var search = ""
    /// The search box is wide while it is being typed in or holds text, and small otherwise.
    @State private var searchOpen = false
    @FocusState private var searchFocused: Bool
    @AppStorage("readSort") private var sort = ReadSort.rating
    /// The fewest stars a Read story needs to be listed; 0 lists every story.
    @AppStorage("readMinimumStars") private var minimumStars = 0

    /// Downloaded stories keep the order the person gives them. Read stories are sorted by
    /// rating (best first), title, or length (shortest first; stories of unknown length last),
    /// with title breaking ties.
    private var shown: [Story] {
        guard page == .read else { return library.stories.filter(\.inDownloads) }
        let words = searchWords
        let link = searchLink
        return library.stories.filter { story in
            // A pasted fanfiction.net address finds that story, whatever chapter or title it names.
            if let link { return story.isRead && story.id == link.id }
            return story.isRead && (story.rating?.stars ?? 0) >= minimumStars && words.allSatisfy { word in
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

    /// The Read page sorted by rating is split under rating headings (★★★, ★★☆, ★☆☆, ☆☆☆).
    /// Sorted by title, it is split by first letter, with the A–Z index down the side.
    private var groups: [(title: String, stories: [Story])] {
        let stories = shown
        guard page == .read else { return [("", stories)] }
        // While searching, stories whose title matches come first, then those that match
        // only by author or summary. Each part keeps the chosen sort.
        if isSearching {
            // A pasted address finds just its own story, with no headings.
            if searchLink != nil { return [("", stories)] }
            let words = searchWords
            let inTitle = stories.filter { story in words.allSatisfy { story.title.localizedStandardContains($0) } }
            let titleIDs = Set(inTitle.map(\.id))
            let elsewhere = stories.filter { !titleIDs.contains($0.id) }
            return [("", inTitle), (Self.otherMatches, elsewhere)].filter { !$0.stories.isEmpty }
        }
        if sort == .length { return [("", stories)] }
        if sort == .title {
            var groups: [(title: String, stories: [Story])] = []
            for story in stories {
                let letter = Self.indexLetter(story.title)
                if groups.last?.title == letter { groups[groups.count - 1].stories.append(story) }
                else { groups.append((letter, [story])) }
            }
            return groups
        }
        return ([Rating.three, .two, .one] as [Rating?] + [nil]).compactMap { rating in
            let matching = stories.filter { $0.rating == rating }
            return matching.isEmpty ? nil : (rating?.label ?? "Unrated", matching)
        }
    }

    /// Letters in the Title sort; stars in the Rating sort, shown as on the story cards.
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

    private static let otherMatches = "Matching author or summary"
    private var searchWords: [String] { search.split(separator: " ").map(String.init) }
    /// The story a pasted fanfiction.net address points to, if the search is one.
    private var searchLink: StoryLink? { StoryLink(search) }
    private var isSearching: Bool { page == .read && !searchWords.isEmpty }
    /// The A–Z index shows in the Title sort, but not over search results.
    private var showsIndex: Bool { page == .read && sort == .title && !isSearching }

    /// A title's first letter, A to Z without accents; titles starting with anything else go under #.
    private static func indexLetter(_ title: String) -> String {
        let first = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .uppercased().first { !$0.isWhitespace }
        guard let first, first.isASCII, first.isLetter else { return "#" }
        return String(first)
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(groups, id: \.title) { group in
                    Section {
                        rows(group.stories)
                    } header: {
                        groupHeader(group.title)
                    }
                    .indexLabel(showsIndex ? group.title : nil)
                }
            }
            .showsSectionIndex(showsIndex)
            // While the search field is active, tapping anywhere in the list puts it down.
            // At other times this gesture is off, so it can't take taps from the rows.
            .simultaneousGesture(TapGesture().onEnded { searchFocused = false },
                                 including: searchFocused ? .all : .subviews)
            .environment(\.editMode, $editMode)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .overlay {
                if shown.isEmpty {
                    if page == .read && !search.isEmpty {
                        ContentUnavailableView.search(text: search)
                    } else if page == .read && minimumStars > 0 {
                        ContentUnavailableView("No Stories with That Rating", systemImage: "star",
                                               description: Text("Choose All from the star menu to see every story."))
                    } else if page == .read {
                        ContentUnavailableView("Nothing Read Yet", systemImage: "checkmark.circle",
                                               description: Text("Stories you mark as read appear here, and so do favorites you load from fanfiction.net."))
                    } else {
                        ContentUnavailableView("No Stories Yet", systemImage: "books.vertical",
                                               description: Text("Tap + and paste the address of a story."))
                    }
                }
            }
            .navigationTitle("Stories")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Int.self) { ReaderView(storyID: $0) }
            .toolbar {
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
                // The heading sits on the bar itself, not in a glass bubble.
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .topBarLeading) { header }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .topBarLeading) { header }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Spacer()
                    Button("Sign In") { downloader.openSignIn() }
                        .disabled(downloader.isRunning)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    TextSettingsButton()
                    Button("Add Story", systemImage: "plus") { isAdding = true }
                    // The Read page is sorted for you, so there is nothing to rearrange there.
                    if page == .downloaded {
                        Button(editMode.isEditing ? "Done" : "Edit") {
                            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                        }
                        .disabled(shown.isEmpty && !editMode.isEditing)
                    }
                }
            }
            .onChange(of: page) { editMode = .inactive; searchFocused = false }
            .onChange(of: searchFocused) {
                // The search box widens while typing in it, and an empty one
                // shrinks back once it loses focus.
                if searchFocused || search.isEmpty {
                    withAnimation(.easeOut(duration: 0.2)) { searchOpen = searchFocused }
                }
            }
            .safeAreaInset(edge: .bottom) { DownloadBar() }
            .sheet(isPresented: $isAdding) { AddStoryView() }
            .fullScreenCover(item: $browsing) { StoryBrowser(story: $0) }
            .alert("Delete “\(storyToDelete?.title ?? "")”?", isPresented: Binding(
                get: { storyToDelete != nil }, set: { if !$0 { storyToDelete = nil } }),
                   presenting: storyToDelete) { story in
                Button("Delete", role: .destructive) {
                    downloader.remove(story.id)
                    // A story also on the Read page stays there; only its chapters go.
                    withAnimation {
                        if story.isRead { library.removeFromDownloads(story.id) } else { library.delete(story.id) }
                    }
                    if shown.isEmpty { editMode = .inactive }
                }
                Button("Cancel", role: .cancel) {}
            } message: { story in
                Text(story.isRead
                     ? "This removes its downloaded chapters from this iPad. It stays on your Read page."
                     : "This removes the story and its downloaded chapters from this iPad. You can add it again later.")
            }
            .alert("Update", isPresented: Binding(
                get: { downloader.updateMessage != nil }, set: { if !$0 { downloader.updateMessage = nil } })
            ) {} message: { Text(downloader.updateMessage ?? "") }
            .alert("Library Problem", isPresented: Binding(
                get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } })
            ) {} message: { Text(library.errorMessage ?? "") }
        }
        .overlay {
            if let request = ratingRequest {
                RatingPopup(story: request.story, finishing: request.finishing) { rating in
                    if request.finishing {
                        downloader.remove(request.story.id)
                        withAnimation { library.markRead(request.story.id, rating: rating) }
                    } else {
                        library.setRating(request.story.id, rating)
                    }
                    closeRating()
                } onClose: { closeRating() }
            }
        }
    }

    /// One section's rows, with their swipe actions. Only the Downloaded page can be rearranged.
    private func rows(_ stories: [Story]) -> some View {
        ForEach(stories) { story in
            row(story)
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    // The first button is the one a full swipe uses.
                    if page == .downloaded {
                        Button("Read", systemImage: "checkmark.circle") {
                            withAnimation(.easeOut(duration: 0.2)) { ratingRequest = RatingRequest(story: story, finishing: true) }
                        }
                        .tint(.blue)
                        Button("Update", systemImage: "arrow.clockwise") {
                            downloader.update(story.link)
                        }
                        .tint(.teal)
                        rateButton(story)
                        browserButton(story)
                    } else {
                        browserButton(story)
                        rateButton(story)
                        if !story.inDownloads {
                            Button("Re-read", systemImage: "arrow.down.circle") {
                                downloader.add(story.link)
                            }
                            .tint(.blue)
                        }
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if page == .downloaded {
                        // Not a destructive role: that would hide the row before the person confirms.
                        Button("Delete", systemImage: "trash") { storyToDelete = story }
                            .tint(.red)
                    }
                }
        }
        .onMove(perform: page == .downloaded ? { library.move(shown.map(\.id), from: $0, to: $1) } : nil)
    }

    private func closeRating() {
        withAnimation(.easeOut(duration: 0.2)) { ratingRequest = nil }
    }

    private func browserButton(_ story: Story) -> some View {
        Button("Browser", systemImage: "globe") { browsing = story }
            .tint(.indigo)
    }

    private func rateButton(_ story: Story) -> some View {
        Button("Rate", systemImage: "star") {
            withAnimation(.easeOut(duration: 0.2)) { ratingRequest = RatingRequest(story: story, finishing: false) }
        }
        .tint(.gray)
    }

    /// The Reading / Read switch in the top-left corner, with the Read page's sort and search to its right.
    private var header: some View {
        HStack(spacing: 16) {
            Picker("Show", selection: $page) {
                ForEach(LibraryPage.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            // Both halves are always the same width, so give them room around "Reading".
            .frame(width: 240)
            if page == .read {
                if !searchOpen { sortPicker; starFilter }
                searchField
            }
        }
        .fixedSize()
    }

    /// Three icons, one chosen: sort by rating, by title, or by length.
    private var sortPicker: some View {
        Picker("Sort", selection: $sort) {
            ForEach(ReadSort.allCases) { option in
                Image(systemName: option.icon).accessibilityLabel(option.label).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }

    /// Shows only stories with at least so many stars: all, 3, 2 or more, or any rating.
    private var starFilter: some View {
        Menu {
            Picker("Show", selection: $minimumStars) {
                Text("All").tag(0)
                Label("3 Stars", systemImage: "star.fill").tag(3)
                Label("2 or 3 Stars", systemImage: "star.leadinghalf.filled").tag(2)
                Label("Any Rating", systemImage: "star").tag(1)
            }
        } label: {
            Label("Filter by Rating", systemImage: "star.fill")
                .labelStyle(.iconOnly)
                // Just a little larger than the star in the sort icons beside it.
                .font(.system(size: 19))
                .imageScale(.medium)
                // Accent colour while a filter is on, so a shortened list is easy to explain.
                .foregroundStyle(minimumStars == 0 ? Color.primary : Color.accentColor)
                .frame(width: 40, height: 40)
                .background(Color(.tertiarySystemFill), in: Circle())
        }
        // Without a fixed size and plain style, the toolbar on an iPad mini folds
        // the whole header away behind this menu's star.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .frame(width: 40, height: 40)
        .fixedSize()
        .accessibilityValue(minimumStars == 0 ? "All" : minimumStars == 1 ? "Any rating" : "\(minimumStars) stars or more")
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: $search)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .focused($searchFocused)
            if !search.isEmpty {
                Button("Clear Search", systemImage: "xmark.circle.fill") {
                    search = ""
                    // Clearing a search that isn't being typed in closes it.
                    if !searchFocused { withAnimation(.easeOut(duration: 0.2)) { searchOpen = false } }
                }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        // Small enough to sit beside the sort icons and star on an iPad mini,
        // and wider while it's in use.
        .frame(width: searchOpen ? 280 : 140, height: 40)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { searchFocused = true }
    }

    /// Read stories with no chapters on the iPad open on fanfiction.net instead.
    @ViewBuilder
    private func row(_ story: Story) -> some View {
        let onDownloads = page == .downloaded
        if !onDownloads && story.downloaded.isEmpty {
            Button { browsing = story } label: { StoryRow(story: story, onDownloads: false) }
                .foregroundStyle(.primary)
        } else {
            NavigationLink(value: story.id) { StoryRow(story: story, onDownloads: onDownloads) }
        }
    }
}

struct StoryRow: View {
    @Environment(Downloader.self) private var downloader
    let story: Story
    /// On the Downloaded page the row shows reading and download progress.
    let onDownloads: Bool

    var body: some View {
        HStack(alignment: .top) {
            Circle()
                .fill(onDownloads ? Color.blue : Color.clear)
                .frame(width: 10, height: 10)
                .padding(.top, 7)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(story.title).font(.title3.bold())
                if !story.author.isEmpty { Text("by \(story.author)").foregroundStyle(.secondary) }
                if !story.summary.isEmpty { Text(story.summary).font(.callout) }
                if !story.details.isEmpty {
                    Text(story.details).font(.caption).foregroundStyle(.secondary)
                }
                if onDownloads { Text(progress).font(.caption.bold()).foregroundStyle(.secondary) }
            }
            Spacer()
            // The rating sits in the top-right corner, above any Resume button.
            VStack(alignment: .trailing, spacing: 10) {
                if let rating = story.rating {
                    RatingIcon(rating: rating)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(rating.label)
                        .padding(.top, 2)
                }
                if onDownloads, !story.isComplete, !downloader.queue.contains(where: { $0.id == story.id }) {
                    Button("Resume", systemImage: "arrow.down.circle") { downloader.add(story.link) }
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var progress: String {
        let reading = "Reading chapter \(story.lastChapter) of \(story.chapters.count)"
        return story.isComplete ? reading
            : "\(reading) · \(story.downloaded.count) of \(story.chapters.count) downloaded"
    }
}

struct DownloadBar: View {
    @Environment(Library.self) private var library
    @Environment(Downloader.self) private var downloader

    var body: some View {
        if case .details(let left) = downloader.phase {
            Text("Filling in story details, \(left) to go. Pages load slowly on purpose.")
                .font(.footnote)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                // The icon's maroon, on this strip only, not behind the toolbar below it.
                .background(Color(red: 0x7a / 255, green: 0x14 / 255, blue: 0x20 / 255), ignoresSafeAreaEdges: [])
        } else if let link = downloader.current {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(library.story(link.id)?.title ?? "New story").bold()
                    Text(status).font(.callout).foregroundStyle(.secondary)
                    if let story = library.story(link.id) {
                        ProgressView(value: Double(story.downloaded.count), total: Double(story.chapters.count))
                    }
                }
                Spacer()
                if downloader.isRunning {
                    Button("Show Page") { downloader.showsBrowser = true }
                } else {
                    Button("Try Again") { downloader.start() }
                }
                Button("Stop", role: .destructive) { downloader.stop() }
            }
            .buttonStyle(.bordered)
            .padding()
            .background(.bar)
        }
    }

    private var status: String {
        switch downloader.phase {
        case .idle: "Waiting"
        case .loading(let chapter): "Downloading chapter \(chapter). Keep the app open."
        case .checking: "Checking for new chapters."
        case .pausing(let next): "Pausing before chapter \(next). Keep the app open."
        case .needsPerson: "fanfiction.net needs you. Tap Show Page."
        case .favorites(let page, let pages): "Loading favorites, page \(page) of \(pages)."
        case .details: "Filling in story details."
        case .failed(let message): message
        }
    }
}

struct AddStoryView: View {
    @Environment(Library.self) private var library
    @Environment(Downloader.self) private var downloader
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://www.fanfiction.net/s/…", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                } header: {
                    Text("Story address")
                } footer: {
                    Text(problem ?? "Chapters download one at a time with a pause between them, so long stories take a while.")
                        .foregroundStyle(problem == nil ? Color.secondary : Color.red)
                }
            }
            .navigationTitle("Add Story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Download", action: add).disabled(address.isEmpty)
                }
            }
        }
    }

    private func add() {
        guard let link = StoryLink(address) else {
            problem = "That isn't a fanfiction.net story address."
            return
        }
        if let story = library.story(link.id), story.inDownloads, story.isComplete {
            problem = "That story is already in your library."
            return
        }
        downloader.add(link)
        dismiss()
    }
}

/// The standard A–Z index down the side of a list (iOS 26 and later; earlier versions show none).
private extension View {
    @ViewBuilder
    func indexLabel(_ label: String?) -> some View {
        if #available(iOS 26.0, *), let label { sectionIndexLabel(Text(label)) } else { self }
    }

    @ViewBuilder
    func showsSectionIndex(_ shows: Bool) -> some View {
        if #available(iOS 26.0, *) { listSectionIndexVisibility(shows ? .visible : .hidden) } else { self }
    }
}
