import Foundation

/// The file the Mac app saves and loads: every story on the Reading and Read pages, with its
/// ratings and reading place, in the iPad's order. Chapters' text isn't included.
struct LibraryFile: Codable, Sendable {
    static let formatName = "FanFic library"
    static let currentVersion = 1

    var format = LibraryFile.formatName
    var version = LibraryFile.currentVersion
    var savedAt = Date()
    var stories: [Story]
    /// Best of stories marked Not Interested.
    var notInterested: [Int]
    /// Set when the Mac sends the file to an iPad, to match the iPad's answer to it.
    var importID: String?

    init(stories: [Story], notInterested: Set<Int>) {
        self.stories = stories.map { story in
            var story = story
            story.downloaded = [] // The text stays on the iPad.
            return story
        }
        self.notInterested = notInterested.sorted()
    }

    struct Problem: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Reads a saved file, refusing anything that isn't one.
    init(data: Data) throws {
        struct Header: Decodable { let format: String; let version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == Self.formatName else {
            throw Problem(message: "That file wasn't saved by FanFic.")
        }
        guard header.version <= Self.currentVersion else {
            throw Problem(message: "That file was saved by a newer version of FanFic.")
        }
        do { self = try JSONDecoder().decode(LibraryFile.self, from: data) }
        catch { throw Problem(message: "That FanFic file is damaged and can't be read.") }
        guard stories.allSatisfy({ $0.id > 0 }) else {
            throw Problem(message: "That FanFic file is damaged and can't be read.")
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

/// The iPad's answer once it has merged a file, left where the Mac can read it.
struct ImportResult: Codable, Sendable {
    /// Both sit beside the Stories folder in the iPad app's Application Support.
    static let importName = "FanFicImport.json"
    static let resultName = "FanFicImportResult.json"

    var importID: String?
    var added = 0
    var updated = 0
    var problem: String?

    var summary: String {
        if let problem { return problem }
        if added == 0 && updated == 0 { return "Everything in the file was already on the iPad." }
        var parts: [String] = []
        if added > 0 { parts.append("\(added) \(added == 1 ? "story" : "stories") added") }
        if updated > 0 { parts.append("\(updated) \(updated == 1 ? "story" : "stories") updated") }
        return parts.joined(separator: ", ") + "."
    }
}
