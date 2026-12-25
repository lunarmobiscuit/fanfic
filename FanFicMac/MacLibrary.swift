import Foundation
import Observation

/// The Mac's copy of the iPad's stories, in the same layout FanFic uses on the iPad:
/// one folder per story holding story.json (chapter files aren't needed here), plus order.json.
/// Each sync replaces it with a fresh copy from the iPad.
@MainActor @Observable
final class MacLibrary {
    private(set) var stories: [Story] = []
    /// Best of stories marked Not Interested on the iPad.
    private(set) var notInterested: Set<Int> = []
    private(set) var connected: iPadSync.Device?
    /// True while anything is being copied to or from the iPad.
    private(set) var isSyncing = false
    private(set) var isSending = false
    var errorMessage: String?
    /// What came of a Load, shown until dismissed.
    var loadMessage: String?
    /// Story folders that couldn't be read, so a saved file is never silently short.
    private var unreadable = 0
    private(set) var lastSync: Date?
    private(set) var lastSyncDevice: String?

    private let root = URL.applicationSupportDirectory.appending(path: "FanFic/Stories")
    /// iPads already synced since they were plugged in, so each plug-in syncs once.
    private var syncedThisConnection: Set<String> = []
    private var watching: Task<Void, Never>?

    init() {
        lastSync = UserDefaults.standard.object(forKey: "lastSync") as? Date
        lastSyncDevice = UserDefaults.standard.string(forKey: "lastSyncDevice")
        load()
    }

    var readStories: [Story] { stories.filter(\.isRead) }

    /// Looks for a plugged-in iPad every few seconds, and syncs when one arrives.
    func startWatching() {
        guard watching == nil else { return }
        watching = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func check() async {
        guard iPadSync.tool != nil else {
            errorMessage = errorMessage ?? iPadSync.Failure.noXcode.localizedDescription
            watching?.cancel()
            return
        }
        let devices = (try? await iPadSync.connectediPads()) ?? []
        // Unplugged iPads sync again the next time they're plugged in.
        syncedThisConnection.formIntersection(devices.map(\.id))
        connected = devices.first
        if let device = devices.first(where: { !syncedThisConnection.contains($0.id) }), !isSyncing {
            await sync(device)
        }
    }

    /// Returns whether the Mac now has a fresh copy.
    @discardableResult
    func syncNow() async -> Bool {
        guard let connected, !isSyncing else { return false }
        return await sync(connected)
    }

    /// Saves the Mac's copy of the Reading and Read lists as one file.
    func save(to url: URL) {
        guard unreadable == 0 else {
            errorMessage = "\(unreadable) of your stories couldn't be read, so nothing was saved. Sync with your iPad, then try again."
            return
        }
        do { try LibraryFile(stories: stories, notInterested: notInterested).encoded().write(to: url, options: .atomic) }
        catch { errorMessage = "The file couldn't be saved. \(error.localizedDescription)" }
    }

    /// Sends a saved file to the iPad app, which merges it with its own stories, then syncs.
    func sendToiPad(_ url: URL) async {
        guard let device = connected, !isSyncing else { return }
        isSyncing = true
        isSending = true
        var result: ImportResult?
        do {
            defer { isSyncing = false; isSending = false }
            var file = try LibraryFile(data: Data(contentsOf: url))
            let id = UUID().uuidString
            file.importID = id
            let copy = FileManager.default.temporaryDirectory.appending(path: "fanfic-load-\(id).json")
            defer { try? FileManager.default.removeItem(at: copy) }
            try file.encoded().write(to: copy)
            try await iPadSync.send(copy, to: device)
            // The iPad app answers within a few seconds if it could be opened.
            for _ in 0..<8 where result == nil {
                try? await Task.sleep(for: .seconds(2))
                if let answer = await iPadSync.importResult(from: device), answer.importID == id { result = answer }
            }
        } catch {
            errorMessage = "The file couldn't be loaded. \(error.localizedDescription)"
            return
        }
        if let result {
            await sync(device)
            loadMessage = result.summary
        } else {
            loadMessage = "The file is on \(device.name). Unlock it and open FanFic there to finish, then choose Sync."
        }
    }

    @discardableResult
    private func sync(_ device: iPadSync.Device) async -> Bool {
        isSyncing = true
        defer { isSyncing = false }
        syncedThisConnection.insert(device.id)
        do {
            let copy = try await iPadSync.copyStories(from: device)
            defer { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
            try keepOnlyDetails(in: copy)
            let fileManager = FileManager.default
            try fileManager.createDirectory(at: root.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: root.path) {
                _ = try fileManager.replaceItemAt(root, withItemAt: copy)
            } else {
                try fileManager.moveItem(at: copy, to: root)
            }
            lastSync = Date()
            lastSyncDevice = device.name
            UserDefaults.standard.set(lastSync, forKey: "lastSync")
            UserDefaults.standard.set(device.name, forKey: "lastSyncDevice")
            load()
            return true
        } catch {
            errorMessage = "Couldn't copy stories from \(device.name). \(error.localizedDescription)"
            return false
        }
    }

    /// The Mac has no reader, so the chapters the iPad downloaded are dropped.
    private func keepOnlyDetails(in folder: URL) throws {
        let fileManager = FileManager.default
        let contents = try fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        guard contents.contains(where: { $0.lastPathComponent == "order.json" || Int($0.lastPathComponent) != nil }) else {
            throw iPadSync.Failure.failed("FanFic on the iPad has no stories yet.")
        }
        for story in contents where Int(story.lastPathComponent) != nil {
            for file in try fileManager.contentsOfDirectory(at: story, includingPropertiesForKeys: nil)
            where file.pathExtension == "html" {
                try fileManager.removeItem(at: file)
            }
        }
    }

    private func load() {
        var loaded: [Story] = []
        unreadable = 0
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where Int(folder.lastPathComponent) != nil {
            if let data = try? Data(contentsOf: folder.appending(path: "story.json")),
               let story = try? JSONDecoder().decode(Story.self, from: data) {
                loaded.append(story)
            } else {
                unreadable += 1
            }
        }
        // The iPad's order, so a saved file keeps it.
        let order = (try? JSONDecoder().decode([Int].self, from: Data(contentsOf: root.appending(path: "order.json")))) ?? []
        let places = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
        stories = loaded.sorted { (places[$0.id] ?? .max, $0.id) < (places[$1.id] ?? .max, $1.id) }
        let marked = try? Data(contentsOf: root.appending(path: "notInterested.json"))
        notInterested = marked.flatMap { try? JSONDecoder().decode(Set<Int>.self, from: $0) } ?? []
    }
}
