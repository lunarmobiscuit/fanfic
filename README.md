# FanFic

An iPad app for reading stories from fanfiction.net offline.

- Sign in to fanfiction.net and load your Favorites, or add stories by link.
- Chapters download in the background, paced slowly on purpose so the site isn't hammered.
- **Reading** lists stories in progress; **Read** lists finished ones, with 1–3 star ratings,
  sorting by rating, title or length, a star filter, and search (paste a story link to find it).
- A clean reading mode hides everything but the text: swipe or tap the bottom corners to turn
  chapters, and tap the bottom centre or pinch to bring the controls back.

## Building

Open `FicReader.xcodeproj` in Xcode (iOS 17 or later). To run it on your own device, change
the signing team and bundle identifier under the FicReader target's Signing & Capabilities.

The app icon's master copy is `Icon/FanFic-icon.svg`; `Icon/render-icon.sh` renders it into
the asset catalog.
