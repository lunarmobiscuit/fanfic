import Foundation

/// Merging a library file sent by the Mac app.
extension Library {
    /// Adds what the iPad doesn't have, and never removes or replaces what it does. Where
    /// both have a rating or a reading place, the iPad's stays.
    func merge(_ file: LibraryFile) throws -> ImportResult {
        var result = ImportResult(importID: file.importID)
        for saved in file.stories {
            if let current = story(saved.id) {
                guard let merged = Self.merged(current, with: saved) else { continue }
                try importStory(merged)
                result.updated += 1
            } else {
                var new = saved
                new.downloaded = []
                new.lastChapter = min(max(saved.lastChapter, 1), max(saved.chapters.count, 1))
                new.lastPosition = min(max(saved.lastPosition, 0), 1)
                try importStory(new)
                result.added += 1
            }
        }
        // A story in the library was chosen after all, so it isn't marked.
        for id in file.notInterested where story(id) == nil { setNotInterested(id, true) }
        return result
    }

    /// The iPad's story with its gaps filled in, or nil if there was nothing to fill.
    private static func merged(_ current: Story, with saved: Story) -> Story? {
        var story = current
        var changed = false
        if story.rating == nil, let rating = saved.rating {
            story.rating = rating
            changed = true
        }
        if saved.isRead, !story.isRead {
            story.inDownloads = current.inDownloads // Stays on the Reading page too.
            story.isRead = true
            changed = true
        }
        if story.words == nil, saved.words != nil {
            story.summary = saved.summary
            story.details = saved.details
            changed = true
        }
        if story.chapters.isEmpty, !saved.chapters.isEmpty {
            story.chapters = saved.chapters
            changed = true
        }
        // The saved place counts only if the story hasn't been started here.
        let notStarted = story.lastChapter == 1 && story.lastPosition == 0
        let savedStarted = saved.lastChapter > 1 || saved.lastPosition > 0
        if story.inDownloads, saved.inDownloads, notStarted, savedStarted,
           (1...max(story.chapters.count, 1)).contains(saved.lastChapter) {
            story.lastChapter = saved.lastChapter
            story.lastPosition = min(max(saved.lastPosition, 0), 1)
            changed = true
        }
        return changed ? story : nil
    }

    /// Looks for a file from the Mac, merges it, and leaves the result for the Mac to read.
    /// Returns nil if there was none, or it is still arriving.
    func importFromMac() -> ImportResult? {
        let folder = importFolder
        let url = folder.appending(path: ImportResult.importName)
        guard let data = try? Data(contentsOf: url) else { importAttempts = 0; return nil }
        var result: ImportResult
        do {
            result = try merge(LibraryFile(data: data))
        } catch {
            // The file may still be on its way, so try a few times before giving up.
            importAttempts += 1
            guard importAttempts >= 5 else { return nil }
            result = ImportResult(problem: error.localizedDescription)
        }
        importAttempts = 0
        try? FileManager.default.removeItem(at: url)
        try? JSONEncoder().encode(result).write(to: folder.appending(path: ImportResult.resultName), options: .atomic)
        return result
    }
}
