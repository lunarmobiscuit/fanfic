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
    private(set) var isSyncing = false
    var errorMessage: String?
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

    func syncNow() async {
        if let connected { await sync(connected) }
    }

    private func sync(_ device: iPadSync.Device) async {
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
        } catch {
            errorMessage = "Couldn't copy stories from \(device.name). \(error.localizedDescription)"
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
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where Int(folder.lastPathComponent) != nil {
            if let data = try? Data(contentsOf: folder.appending(path: "story.json")),
               let story = try? JSONDecoder().decode(Story.self, from: data) {
                loaded.append(story)
            }
        }
        stories = loaded
        let marked = try? Data(contentsOf: root.appending(path: "notInterested.json"))
        notInterested = marked.flatMap { try? JSONDecoder().decode(Set<Int>.self, from: $0) } ?? []
    }
}
