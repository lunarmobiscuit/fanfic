import SwiftUI

/// Fonts that come with iPadOS. The raw value is what gets saved.
enum ReaderFont: String, CaseIterable, Identifiable {
    case newYork = "New York"
    case georgia = "Georgia"
    case palatino = "Palatino"
    case times = "Times New Roman"
    case sanFrancisco = "San Francisco"
    case avenir = "Avenir Next"
    case helvetica = "Helvetica Neue"

    var id: String { rawValue }

    var css: String {
        switch self {
        case .newYork: "ui-serif, Georgia, serif"
        case .georgia, .palatino, .times: "'\(rawValue)', serif"
        case .sanFrancisco: "-apple-system, sans-serif"
        case .avenir, .helvetica: "'\(rawValue)', sans-serif"
        }
    }

    func font(size: Int) -> Font {
        switch self {
        case .newYork: .system(size: CGFloat(size), design: .serif)
        case .sanFrancisco: .system(size: CGFloat(size))
        default: .custom(rawValue, fixedSize: CGFloat(size))
        }
    }
}

/// The saved reading preferences, shared by the home page and the reader.
struct TextSettings: DynamicProperty {
    @AppStorage("fontSize") var size = 14
    @AppStorage("font") var font = ReaderFont.newYork
}

struct TextSettingsButton: View {
    @State private var isShown = false

    var body: some View {
        Button("Text Settings", systemImage: "textformat.size") { isShown = true }
            .popover(isPresented: $isShown) { TextSettingsView() }
    }
}

struct TextSettingsView: View {
    var settings = TextSettings()

    var body: some View {
        Form {
            Picker("Font", selection: settings.$font) {
                ForEach(ReaderFont.allCases) { Text($0.rawValue).tag($0) }
            }
            Stepper("Size: \(settings.size) pt", value: settings.$size, in: 10...36)
            Section("Preview") {
                Text("It was a dark and stormy night, and the last chapter was still downloading.")
                    .font(settings.font.font(size: settings.size))
            }
        }
        .frame(minWidth: 380, minHeight: 400)
    }
}
