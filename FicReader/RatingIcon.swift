import SwiftUI

/// Three stars, filled up to the rating; no rating shows three empty stars. Not Good is
/// a single red star with a minus sign.
struct RatingIcon: View {
    let rating: Rating?

    var body: some View {
        if rating == .notGood {
            NotGoodStar()
        } else {
            HStack(spacing: 2) {
                ForEach(1...3, id: \.self) { star in
                    Image(systemName: star <= (rating?.stars ?? 0) ? "star.fill" : "star")
                }
            }
        }
    }
}

/// Sized by the font, like the star symbols beside it.
struct NotGoodStar: View {
    /// Drawn as an empty star, for choosing the rating when it isn't the current one.
    var isLit = true

    var body: some View {
        Image(systemName: isLit ? "star.fill" : "star")
            .foregroundStyle(.red)
            .overlay {
                GeometryReader { star in
                    Capsule()
                        .fill(isLit ? Color.white : Color.red)
                        .frame(width: star.size.width * 0.25, height: star.size.height * 0.11)
                        .position(x: star.size.width / 2, y: star.size.height * 0.54)
                }
            }
    }
}

/// Marks a story on the Best of page the person doesn't want to read.
struct NotInterestedIcon: View {
    static let symbol = "star.slash"
    var body: some View {
        Image(systemName: Self.symbol).accessibilityLabel("Not Interested")
    }
}

extension NotGoodStar {
    /// The red star as a picture, since menus only show images, in its own colors.
    @MainActor static let menuImage: Image = {
        #if os(macOS)
        let renderer = ImageRenderer(content: NotGoodStar().font(.system(size: 13)))
        renderer.scale = 2
        let image = renderer.nsImage ?? NSImage()
        image.isTemplate = false
        return Image(nsImage: image)
        #else
        let renderer = ImageRenderer(content: NotGoodStar().font(.system(size: 17)))
        renderer.scale = 3
        return Image(uiImage: (renderer.uiImage ?? UIImage()).withRenderingMode(.alwaysOriginal))
        #endif
    }()
}

/// A small bubble, such as "READ", in the app icon's background color unless given another.
struct StoryTag: View {
    let text: String
    var color = Color.iconBackground

    var body: some View {
        Text(text)
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color, in: Capsule())
            .fixedSize()
    }
}

extension Color {
    /// The app icon's background.
    static let iconBackground = Color(red: 0x40 / 255, green: 0x0a / 255, blue: 0x10 / 255)
}
