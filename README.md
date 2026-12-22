# FanFic

FanFic is an iPad app for reading stories from [fanfiction.net](https://www.fanfiction.net)
offline. Add the stories you want to read, let them download, and read them anywhere,
in a clean, distraction-free reader, with no network needed.

FanFic is an independent project and is not affiliated with fanfiction.net.

## Getting stories

- **Load your Favorites.** Sign in to fanfiction.net inside the app, and FanFic reads your
  Favorites list and adds every story on it.
- **Add a single story** by pasting its link.
- **Downloads run in the background**, one chapter at a time. They are paced slowly on
  purpose (a chapter every 10–16 seconds) so the app is gentle on the site. A strip at the
  bottom of the screen shows what's still being fetched.
- **Story details** (summary, word count, rating, status and so on) are filled in for every
  story, including ones you've already finished.

## Two pages: Reading and Read

**Reading** holds the stories you're in the middle of, each showing which chapter you're on.
Swipe a story to mark it read, check for new chapters, rate it or open it on the web.

**Read** holds the stories you've finished, ready to find again or re-read:

- **Ratings** of one to three stars, set when you finish a story or any time after.
- **Sorting** by rating (grouped under ★★★, ★★☆, ★☆☆ and unrated), by title (with an A–Z
  index along the side) or by length.
- **A star filter** to show everything, only three-star stories, two stars and up, or any
  rated story.
- **Search** across titles, authors and summaries. Title matches come first. Paste a
  fanfiction.net link to jump straight to that story.
- Swipe a finished story to re-read it, which downloads its chapters again.
- Finished stories whose chapters aren't on the iPad open on fanfiction.net instead.

## The reader

- Picks up exactly where you left off, in every story.
- Adjustable text: choose the font and size.
- A chapter list for jumping anywhere in the story.
- **Clean mode** hides everything but the text. Tap the page to enter it, then:
  - swipe left or right to slide to the next or previous chapter,
  - tap the bottom-left or bottom-right corner to go back or forward a chapter,
  - tap the bottom centre, or pinch with two fingers, to bring the controls back.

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
