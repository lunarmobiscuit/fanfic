import Foundation

/// A story address such as https://www.fanfiction.net/s/8186071/1/Harry-Crow
struct StoryLink: Equatable, Sendable {
    let id: Int
    let slug: String

    init(id: Int, slug: String) {
        self.id = id
        self.slug = slug
    }

    init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let parts = URLComponents(string: text),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host?.lowercased(),
              ["fanfiction.net", "www.fanfiction.net", "m.fanfiction.net"].contains(host)
        else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        guard path.count >= 2, path[0] == "s", let id = Int(path[1]), id > 0 else { return nil }
        self.id = id
        self.slug = path.count >= 4 ? path[3] : ""
    }

    func url(chapter: Int) -> URL {
        var url = URL(string: "https://www.fanfiction.net/s/\(id)/\(chapter)/")!
        if !slug.isEmpty { url.append(path: slug) }
        return url
    }
}

struct Chapter: Codable, Identifiable, Hashable, Sendable {
    let number: Int
    let title: String
    var id: Int { number }
}

struct Story: Codable, Identifiable, Sendable {
    let id: Int
    let slug: String
    var title: String
    var author: String
    var summary: String
    var details: String
    var chapters: [Chapter]
    var downloaded: Set<Int> = []
    var addedAt = Date()
    /// Listed on the Read page.
    var isRead = false
    var rating: Rating?
    /// Listed on the Downloaded page. A story being re-read is on both pages.
    /// Nil in stories saved before that was possible: those were on one page only.
    var listedInDownloads: Bool?

    var inDownloads: Bool {
        get { listedInDownloads ?? !isRead }
        set { listedInDownloads = newValue }
    }
    var lastChapter = 1
    /// How far through `lastChapter` the reader is, from 0 to 1.
    var lastPosition = 0.0

    var link: StoryLink { StoryLink(id: id, slug: slug) }
    /// Favorites arrive with only a title, author and dates. A story whose page
    /// has been read once has its chapter list, summary and full details.
    var needsDetails: Bool { chapters.isEmpty }
    /// The length from the details ("Words: 161,767"), once the story's page has been read.
    var words: Int? {
        guard let range = details.range(of: #"Words: [\d,]+"#, options: .regularExpression) else { return nil }
        return Int(details[range].dropFirst(7).filter(\.isNumber))
    }
    /// The Read page's rating menu: 0 lets every story through, 1 to 3 those with at least
    /// so many stars, and Not Good's value only those rated Not Good.
    func passes(ratingFilter: Int) -> Bool {
        switch ratingFilter {
        case 0: true
        case Rating.notGood.rawValue: rating == .notGood
        default: (rating?.stars ?? 0) >= ratingFilter
        }
    }
    /// Also true of stories downloaded before their details were filled in.
    var lacksDetails: Bool { needsDetails || words == nil }
    /// 5,000 words or fewer. False while the length isn't known yet.
    var isShort: Bool { words.map { $0 <= 5000 } ?? false }
    /// Every chapter is on the iPad. A story still waiting for its first page has no chapter list yet.
    var isComplete: Bool { !chapters.isEmpty && nextMissingChapter == nil }
    var nextMissingChapter: Int? {
        chapters.first { !downloaded.contains($0.number) }?.number
    }
}

/// How much a person liked a story: one to three stars, or Not Good, which is below
/// having no rating.
enum Rating: Int, CaseIterable, Identifiable, Sendable, Codable {
    case notGood = -1, one = 1, two, three
    static let starred: [Rating] = [.one, .two, .three]
    var id: Int { rawValue }
    var stars: Int { rawValue }
    /// For sorting, best first. Unrated stories come after one star, and Not Good last.
    static func rank(_ rating: Rating?) -> Int { 3 - (rating?.rawValue ?? 0) }
    var label: String {
        switch self {
        case .notGood: "Not Good"
        case .one: "1 Star"
        default: "\(stars) Stars"
        }
    }

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let stars = try? value.decode(Int.self), let rating = Rating(rawValue: stars) {
            self = rating
            return
        }
        // Ratings saved as thumbs: thumbs up became one star, double thumbs up three.
        switch try value.decode(String.self) {
        case "double": self = .three
        default: self = .one
        }
    }
}

/// One story found on fanfiction.net's favorites page.
struct FavoriteStory: Codable, Sendable {
    let id: Int
    let slug: String
    let title: String
    let author: String
    let summary: String
    let details: String
}

/// What favorites.js returns for one favorites page.
struct FavoritesPage: Decodable, Sendable {
    let ready: Bool
    var signedOut = false
    var stories: [FavoriteStory] = []
    var next: String?
    var pages = 1
    /// Page links by their number, for pages that have no "Next" link.
    var numbered: [String: String] = [:]

    private enum CodingKeys: String, CodingKey { case ready, signedOut, stories, next, pages, numbered }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        ready = try values.decode(Bool.self, forKey: .ready)
        signedOut = try values.decodeIfPresent(Bool.self, forKey: .signedOut) ?? false
        stories = try values.decodeIfPresent([FavoriteStory].self, forKey: .stories) ?? []
        next = try values.decodeIfPresent(String.self, forKey: .next)
        pages = try values.decodeIfPresent(Int.self, forKey: .pages) ?? 1
        numbered = try values.decodeIfPresent([String: String].self, forKey: .numbered) ?? [:]
    }
}

/// What the extraction script returns for one page.
struct ChapterPage: Decodable, Sendable {
    let title: String
    let author: String
    let summary: String
    let details: String
    let chapters: [String]
    let html: String
}
