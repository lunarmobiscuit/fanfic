# FanFic

FanFic is an iPad app for reading stories from [fanfiction.net](https://www.fanfiction.net)
offline. Add the stories you want to read, let them download, and read them anywhere,
in a clean, distraction-free reader, with no network needed.

FanFic is an independent project and is not affiliated with fanfiction.net.

<p align="center">
  <img src="Screenshots/reading.png" width="400" alt="The Reading page, listing stories in progress with the chapter reached in each">
  <img src="Screenshots/read-by-rating.png" width="400" alt="The Read page, sorted by rating, with three-star stories at the top">
</p>

## Getting stories

- **Load your Favorites.** Sign in to fanfiction.net inside the app, and FanFic reads your
  Favorites list and adds every story automatically.
- **Add a single story** by pasting its link.
- **Downloads run in the background**, one chapter at a time.
- **Story details** meta data for every story.

## Two pages: Reading and Read

**Reading** holds the stories you're reading or queued up for reading, each showing which chapter you're on.
Swipe a story to mark it read, check for new chapters, rate it or open it on the web.

**Read** holds the stories you've finished, ready to find again or re-read:

- **Ratings** of one to three stars, set when you finish a story or any time after.
- **Sorting** by rating (grouped under ★★★, ★★☆, ★☆☆ and unrated), by title (with an A–Z
  index along the side) or by length.
- **Search** across titles, authors and summaries. Title matches come first. Paste a
  fanfiction.net link to jump straight to that story.

<p align="center">
  <img src="Screenshots/read-search.png" width="400" alt="The Read page searching for Hermione, with stories whose titles match listed first">
</p>

## The reader

- The stories are cached on your iPad, readable offline.
- Adjustable text: choose the font and size.
- **Clean mode** hides everything but the text. Tap to enter, swipe to navigate, pinch to leave.

<p align="center">
  <img src="Screenshots/reader.png" width="400" alt="A chapter open in the reader, with the chapter list, text settings and chapter arrows">
  <img src="Screenshots/clean-mode.png" width="400" alt="The same chapter in clean mode, showing only the text">
</p>

## Building

FanFic is a SwiftUI app with no third-party dependencies. It needs Xcode and runs on
iPadOS 17 or later.

1. Open `FicReader.xcodeproj` in Xcode.
2. Under the FicReader target's **Signing & Capabilities**, choose your own team and change
   the bundle identifier to one of your own.
3. Pick your iPad (or an iPad simulator) and run.

The app icon's master copy is `Icon/FanFic-icon.svg`. `Icon/render-icon.sh` renders it into
the asset catalog.

## License

FanFic is released under the [MIT License](LICENSE).
