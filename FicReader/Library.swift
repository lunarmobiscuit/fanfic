import Foundation
import Observation
import SwiftUI

/// The downloaded stories. Each one is a folder: story.json plus one HTML file per chapter.
/// order.json holds the story ids in the order they are listed.
@MainActor @Observable
final class Library {
    private(set) var stories: [Story] = []
    /// Best of stories the person doesn't want to read. Kept with the stories, apart from the
    /// Best of lists, so refreshing those leaves it alone.
    private(set) var notInterested: Set<Int> = []
    var errorMessage: String?
    private let root: URL
    /// Where the Mac app leaves a file to merge.
    var importFolder: URL { root.deletingLastPathComponent() }
    @ObservationIgnored var importAttempts = 0

    init(root: URL = URL.applicationSupportDirectory.appending(path: "Stories")) {
        self.root = root
        load()
    }

    func story(_ id: Int) -> Story? { stories.first { $0.id == id } }

    func html(story id: Int, chapter: Int) -> String? {
        try? String(contentsOf: chapterURL(id, chapter), encoding: .utf8)
    }

    /// Saves a chapter, creating the story first if this is a new one.
    func save(_ page: ChapterPage, chapter: Int, link: StoryLink) throws {
        var story = story(link.id) ?? Story(
            id: link.id, slug: link.slug, title: page.title, author: page.author,
            summary: page.summary, details: page.details, chapters: [])
        // A story listed before its first page was read gets its details from this page.
        if story.chapters.isEmpty || story.words == nil {
            if !page.title.isEmpty { story.title = page.title }
            if !page.author.isEmpty { story.author = page.author }
            if !page.summary.isEmpty { story.summary = page.summary }
            if !page.details.isEmpty { story.details = page.details }
        }
        let titles = page.chapters.isEmpty ? [page.title] : page.chapters
        story.chapters = titles.enumerated().map { Chapter(number: $0.offset + 1, title: $0.element) }

        try FileManager.default.createDirectory(at: folder(link.id), withIntermediateDirectories: true)
        try page.html.write(to: chapterURL(link.id, chapter), atomically: true, encoding: .utf8)
        story.downloaded.insert(chapter)
        try store(story)
    }

    func setPosition(story id: Int, chapter: Int, position: Double) {
        guard var story = story(id) else { return }
        story.lastChapter = chapter
        story.lastPosition = min(max(position, 0), 1)
        do { try store(story) } catch { errorMessage = error.localizedDescription }
    }

    func setRating(_ id: Int, _ rating: Rating?) {
        guard var story = story(id) else { return }
        story.rating = rating
        do { try store(story) } catch { errorMessage = error.localizedDescription }
    }

    /// Moves a story to the Read page and removes its downloaded chapters. A story
    /// that was being re-read is already on the Read page, so it isn't listed twice.
    /// A nil rating keeps any rating the story already has.
    func markRead(_ id: Int, rating: Rating?) {
        guard var story = story(id) else { return }
        removeChapters(of: &story)
        story.isRead = true
        if let rating { story.rating = rating }
        do { try store(story) } catch { errorMessage = error.localizedDescription }
    }

    /// Marks a Best of story as one not to read, or takes that back.
    func setNotInterested(_ id: Int, _ marked: Bool) {
        guard notInterested.contains(id) != marked else { return }
        if marked { notInterested.insert(id) } else { notInterested.remove(id) }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try JSONEncoder().encode(notInterested.sorted()).write(to: notInterestedURL, options: .atomic)
        } catch { errorMessage = error.localizedDescription }
    }

    /// Lists a story at the bottom of the Downloaded page too, ready to download, keeping
    /// it on the Read page if it's there. A story new to the library is listed right away,
    /// with whatever is known about it, so it shows while it waits its turn.
    func addToDownloads(_ link: StoryLink, known: Story? = nil) {
        let id = link.id
        guard var story = story(id) else {
            let title = link.slug.replacingOccurrences(of: "-", with: " ")
            let new = Story(id: id, slug: link.slug, title: known?.title ?? (title.isEmpty ? "New story" : title),
                            author: known?.author ?? "", summary: known?.summary ?? "",
                            details: known?.details ?? "", chapters: [])
            do { try store(new) } catch { errorMessage = error.localizedDescription }
            return
        }
        guard !story.inDownloads else { return }
        story.inDownloads = true
        do {
            try store(story)
            stories.removeAll { $0.id == id }
            stories.append(story)
            try saveOrder()
        } catch { errorMessage = error.localizedDescription }
    }

    /// Takes a story that is also on the Read page off the Downloaded page,
    /// removing its chapters.
    func removeFromDownloads(_ id: Int) {
        guard var story = story(id) else { return }
        removeChapters(of: &story)
        do { try store(story) } catch { errorMessage = error.localizedDescription }
    }

    private func removeChapters(of story: inout Story) {
        for chapter in story.downloaded { try? FileManager.default.removeItem(at: chapterURL(story.id, chapter)) }
        story.downloaded = []
        story.inDownloads = false
        story.lastChapter = 1
        story.lastPosition = 0
    }

    /// Fills in a story's summary, details and chapter list from its first page,
    /// without keeping the chapter itself.
    func updateDetails(_ id: Int, from page: ChapterPage) {
        guard var story = story(id) else { return }
        if !page.title.isEmpty { story.title = page.title }
        if !page.author.isEmpty { story.author = page.author }
        if !page.summary.isEmpty { story.summary = page.summary }
        if !page.details.isEmpty { story.details = page.details }
        let titles = page.chapters.isEmpty ? [page.title] : page.chapters
        story.chapters = titles.enumerated().map { Chapter(number: $0.offset + 1, title: $0.element) }
        do { try store(story) } catch { errorMessage = error.localizedDescription }
    }

    /// Adds favorites to the Read page with one star, keeping their order, and
    /// skips any story already in the library. Returns how many were added.
    @discardableResult
    func addRead(_ found: [FavoriteStory]) -> Int {
        var added: [Story] = []
        var seen = Set(stories.map(\.id))
        do {
            for favorite in found where seen.insert(favorite.id).inserted {
                var story = Story(id: favorite.id, slug: favorite.slug, title: favorite.title,
                                  author: favorite.author, summary: favorite.summary,
                                  details: favorite.details, chapters: [])
                story.isRead = true
                story.inDownloads = false
                story.rating = .one // The person can raise it later.
                try write(story)
                added.append(story)
            }
        } catch { errorMessage = error.localizedDescription }
        stories.insert(contentsOf: added, at: 0)
        do { try saveOrder() } catch { errorMessage = error.localizedDescription }
        return added.count
    }

    /// Reorders the stories on one page. `ids` is that page's list as shown.
    func move(_ ids: [Int], from source: IndexSet, to destination: Int) {
        var moved = ids
        moved.move(fromOffsets: source, toOffset: destination)
        let shown = Set(ids)
        let byID = Dictionary(stories.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let slots = stories.indices.filter { shown.contains(stories[$0].id) }
        for (slot, id) in zip(slots, moved) { if let story = byID[id] { stories[slot] = story } }
        do { try saveOrder() } catch { errorMessage = error.localizedDescription }
    }

    /// Removes the story and its chapters from the iPad for good.
    func delete(_ id: Int) {
        do {
            try FileManager.default.removeItem(at: folder(id))
            stories.removeAll { $0.id == id }
            try saveOrder()
        } catch { errorMessage = error.localizedDescription }
    }

    private func saveOrder() throws {
        try JSONEncoder().encode(stories.map(\.id)).write(to: orderURL, options: .atomic)
    }

    private func write(_ story: Story) throws {
        try FileManager.default.createDirectory(at: folder(story.id), withIntermediateDirectories: true)
        try JSONEncoder().encode(story).write(to: folder(story.id).appending(path: "story.json"), options: .atomic)
    }

    /// Saves a story merged from a file. One that's new goes to the bottom.
    func importStory(_ story: Story) throws { try store(story) }

    private func store(_ story: Story) throws {
        try write(story)
        if let index = stories.firstIndex(where: { $0.id == story.id }) {
            stories[index] = story
        } else {
            stories.append(story) // New stories go to the bottom.
            try saveOrder()
        }
    }

    private func load() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where Int(folder.lastPathComponent) != nil {
            do {
                let data = try Data(contentsOf: folder.appending(path: "story.json"))
                stories.append(try JSONDecoder().decode(Story.self, from: data))
            } catch {
                errorMessage = "Story \(folder.lastPathComponent) couldn't be opened: \(error.localizedDescription)"
            }
        }
        if let data = try? Data(contentsOf: notInterestedURL) {
            do { notInterested = try JSONDecoder().decode(Set<Int>.self, from: data) }
            catch { errorMessage = "The Not Interested list couldn't be opened: \(error.localizedDescription)" }
        }
        let order = (try? JSONDecoder().decode([Int].self, from: Data(contentsOf: orderURL))) ?? []
        let places = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
        // Any story missing from the saved order goes first, newest at the top.
        stories.sort {
            let (a, b) = (places[$0.id] ?? -1, places[$1.id] ?? -1)
            return a == b ? $0.addedAt > $1.addedAt : a < b
        }
        rateEarlierFavorites()
        tidyEarlierReadStories()
    }

    /// Stories marked read before marking read removed chapters and asked for a
    /// rating lose their chapters and get one star, once. Stories being re-read
    /// are on the Downloaded page too and keep theirs.
    private func tidyEarlierReadStories() {
        let key = "earlierReadStoriesTidied"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        for index in stories.indices where stories[index].isRead && !stories[index].inDownloads {
            var story = stories[index]
            guard !story.downloaded.isEmpty || story.rating == nil else { continue }
            removeChapters(of: &story)
            if story.rating == nil { story.rating = .one }
            do { try write(story) } catch { errorMessage = error.localizedDescription; return }
            stories[index] = story
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    /// Favorites loaded before they came with a rating get one star, once. They are
    /// the read stories that were never downloaded or rated.
    private func rateEarlierFavorites() {
        let key = "favoritesRatedThumbsUp"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        for index in stories.indices
        where stories[index].isRead && stories[index].rating == nil && stories[index].needsDetails {
            stories[index].rating = .one
            do { try write(stories[index]) } catch { errorMessage = error.localizedDescription; return }
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    private var orderURL: URL { root.appending(path: "order.json") }
    private var notInterestedURL: URL { root.appending(path: "notInterested.json") }
    private func folder(_ id: Int) -> URL { root.appending(path: String(id)) }
    private func chapterURL(_ id: Int, _ chapter: Int) -> URL { folder(id).appending(path: "\(chapter).html") }
}
