import SwiftUI

@main
struct FanFicMacApp: App {
    @State private var library = MacLibrary()

    var body: some Scene {
        Window("FanFic", id: "read") {
            ReadView()
                .environment(library)
                .frame(minWidth: 560, minHeight: 400)
                .task { library.startWatching() }
        }
        .defaultSize(width: 820, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .newItem) {
                Button("Sync from iPad") { Task { await library.syncNow() } }
                    .keyboardShortcut("r")
                    .disabled(library.connected == nil || library.isSyncing)
            }
        }
    }
}
