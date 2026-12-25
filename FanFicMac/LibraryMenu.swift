import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Sync, Save and Load, shown in the toolbar's drop-down menu and the File menu.
struct LibraryMenuItems: View {
    let library: MacLibrary

    var body: some View {
        Button("Sync", systemImage: "arrow.trianglehead.2.clockwise") { Task { await library.syncNow() } }
            .keyboardShortcut("r")
            .disabled(library.connected == nil || library.isSyncing)
        Button("Save…", systemImage: "square.and.arrow.down") { Task { await save() } }
            .keyboardShortcut("s")
            .disabled(library.isSyncing || (library.connected == nil && library.stories.isEmpty))
        Button("Load…", systemImage: "square.and.arrow.up") { load() }
            .keyboardShortcut("o")
            .disabled(library.connected == nil || library.isSyncing)
    }

    /// Saves the iPad's stories as they are now if it's plugged in, or else as last synced.
    private func save() async {
        if library.connected != nil {
            guard await library.syncNow() else { return }
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "FanFic Library \(Date().formatted(.iso8601.year().month().day())).json"
        panel.message = "Saves your Reading and Read lists, with ratings and reading places."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        library.save(to: url)
    }

    private func load() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.prompt = "Load"
        panel.message = "Choose a FanFic library file. Its stories are added to the ones on your iPad."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await library.sendToiPad(url) }
    }
}
