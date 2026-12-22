import Foundation
import Observation
import SwiftUI

/// The downloaded stories. Each one is a folder: story.json plus one HTML file per chapter.
/// order.json holds the story ids in the order they are listed.
@MainActor @Observable
final class Library {
    private(set) var stories: [Story] = []
    var errorMessage: String?
    private let root: URL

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

    /// Lists a story on the Downloaded page too, ready to download, keeping it on
    /// the Read page if it's there.
    func addToDownloads(_ id: Int) {
        guard var story = story(id), !story.inDownloads else { return }
        story.inDownloads = true
        do { try store(story) } catch { errorMessage = error.localizedDescription }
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

    private func store(_ story: Story) throws {
        try write(story)
        if let index = stories.firstIndex(where: { $0.id == story.id }) {
            stories[index] = story
        } else {
            stories.insert(story, at: 0)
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
        let order = (try? JSONDecoder().decode([Int].self, from: Data(contentsOf: orderURL))) ?? []
        let places = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
        // Any story missing from the saved order goes first, newest at the top.
        stories.sort {
            let (a, b) = (places[$0.id] ?? -1, places[$1.id] ?? -1)
            return a == b ? $0.addedAt > $1.addedAt : a < b
        }
        rateEarlierFavorites()
        tidyEarlierReadStories()
        rateFavoritesPageStories()
        rateBestOfTheBest()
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
    /// One-time: stories in "The best of the best" section of lunarmobiscuit.com/harry-potter get 3 stars.
    private func rateBestOfTheBest() {
        let key = "bestOfTheBestRatedThreeStars"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        for index in stories.indices
        where Self.threeStarStories.contains(stories[index].id) && stories[index].rating != .three {
            stories[index].rating = .three
            do { try write(stories[index]) } catch { errorMessage = error.localizedDescription; return }
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    private static let threeStarStories: Set<Int> = [
        5782108, 10636246, 12975806, 10070079, 11463030, 12155794, 12886674, 13954844, 7038840, 5244813,
        14000629, 10690435, 6439871, 9750991, 10937871, 6855183, 13946089, 13133746, 13445758, 14034627,
        14015303, 6511737, 10101403, 12548959, 13460086, 13336501, 14112505, 8186071, 3160475, 5820125,
        11995519, 9048823, 12562072, 4068153, 13713964, 13140418, 11898648, 13915969, 13235502, 13455978,
        9444812, 10766595, 9963013, 13974760, 8101469, 13581651, 10485934, 5446275, 10996537, 12188150,
        12357903, 13138757, 13022013, 12231363, 11811498, 11951322, 13161688, 11487772, 9495799, 12744735,
        10649604, 9774121, 5835213, 12177763, 12563401, 5071058, 13875744, 12723602, 2156663, 6031176,
        9766604, 11033616,
    ]

    /// One-time: stories in the "Long stories worth reading" and "Quick, short, fun stories" sections
    /// of lunarmobiscuit.com/harry-potter get 2 stars. Stories not in the library are skipped.
    private func rateFavoritesPageStories() {
        let key = "favoritesPageRatedTwoStars"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        for index in stories.indices where Self.twoStarStories.contains(stories[index].id) {
            stories[index].rating = .two
            do { try write(stories[index]) } catch { errorMessage = error.localizedDescription; return }
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    private static let twoStarStories: Set<Int> = [
        5178251, 4393951, 14069135, 5602286, 10814626, 4357909, 13971106, 13764970, 8289640, 13586310,
        11326267, 3736151, 13818915, 14162628, 11697407, 12910629, 10728064, 13794583, 13805431, 8197451,
        13053991, 8509020, 8502353, 3655940, 14061679, 13815504, 13740353, 8286141, 8895954, 10349675,
        2771223, 10516162, 12805587, 13873171, 3290886, 10991501, 6737085, 13575326, 8274000, 6992471,
        12407442, 5189916, 12637568, 13722079, 4801140, 2275101, 14127708, 4536005, 4745329, 12442788,
        12879819, 13490512, 5077573, 14105080, 1461571, 5498748, 11863248, 6035532, 14080910, 13986094,
        13984261, 13617073, 12779488, 4334542, 10610076, 9977668, 7222456, 11027125, 6311215, 6554334,
        6944370, 13791274, 8678295, 6413108, 12101842, 5967610, 6626056, 13764597, 13661038, 5485394,
        13671859, 10871795, 14018403, 6392543, 12677151, 13645591, 13683806, 13775836, 14209284, 2950571,
        14153058, 13890738, 7619993, 13553502, 11703507, 11995521, 13667486, 14061769, 13828136, 4818951,
        10322897, 13667926, 13737681, 11578769, 12942599, 9132770, 13635950, 14176346, 11842088, 12902364,
        10938984, 11732807, 13595077, 13249509, 10643798, 13948990, 14074007, 11583668, 13323518, 13963318,
        13580230, 4745452, 10911591, 10238948, 13647611, 14039249, 13159603, 3941656, 2318355, 5201691,
        10633160, 5940343, 14179786, 13266686, 13069254, 13766157, 2416169, 13647810, 9769093, 12900160,
        12855052, 12162263, 13762428, 13872760, 13089071, 13762036, 13539450, 9037628, 13785273, 12241361,
        13732257, 13941385, 8814161, 14152032, 14150086, 2783534, 11189707, 13580753, 13846168, 9891519,
        13784583, 12760388, 6693259, 7395979, 12889994, 13398738, 13696477, 7470334,
    ]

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
    private func folder(_ id: Int) -> URL { root.appending(path: String(id)) }
    private func chapterURL(_ id: Int, _ chapter: Int) -> URL { folder(id).appending(path: "\(chapter).html") }
}
