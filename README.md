# Gallerybeam

Turn an iPhone into a local media server. Other devices join the iPhone's
Personal Hotspot (or the same Wi-Fi) and browse its photos and videos in any
web browser. There is no internet and no cloud.

- Photos open full size and videos stream with seeking.
- Images, Videos and Albums views, with nested album folders.
- A virtualised grid stays fast with 50,000+ items.
- HEIC→JPEG and HEVC→H.264 conversion happens only for browsers that need it.
- "Save offline" keeps a copy in the browser to watch after the phone leaves,
  for one item or a whole selection.
- AirPlay from the app: videos and photo slideshows (with music) play on an
  Apple TV or AirPlay TV and keep playing with the iPhone locked.
- With Screen Mirroring or an HDMI cable, the photo you're viewing fills the TV.
- Access is by link token (QR code) or PIN, with a lockout after 5 wrong PINs.
  The link and PIN are new for every session.
- Only devices on the hotspot or Wi-Fi subnets can connect. Requests over
  mobile data are refused.
- It's free, with no accounts, ads or size limits.

## Screenshots

| Laptop (light) | Laptop (dark) |
|---|---|
| ![Photos, light](docs/screenshots/web-desktop-photos-light.png) | ![Photos, dark](docs/screenshots/web-desktop-photos-dark.png) |
| ![Albums](docs/screenshots/web-desktop-albums-light.png) | ![Albums, dark](docs/screenshots/web-desktop-albums-dark.png) |

| Phone browser | Menu | PIN | iPhone app |
|---|---|---|---|
| ![Phone](docs/screenshots/web-phone-photos-light.png) | ![Menu](docs/screenshots/web-phone-menu-dark.png) | ![PIN](docs/screenshots/web-phone-pin-light.png) | ![App](docs/screenshots/iphone-sharing-light.png) |

More screenshots are in [docs/screenshots](docs/screenshots). The iPhone app's
screenshots are taken in the iOS Simulator by the GitHub Actions workflow.

## Build it

App Store submission notes: [docs/APP-STORE.md](docs/APP-STORE.md).


See **[docs/BUILD-MAC.md](docs/BUILD-MAC.md)** for building and running on your iPhone with Xcode.

## Develop it

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for the layout, tests and
dev server, and [docs/API.md](docs/API.md) for the HTTP API between the app
and the browser.

| Part | Where | Tested here |
|---|---|---|
| HTTP API, auth, streaming, caches | `ios/GallerybeamKit` | `swift test` (Linux and macOS) |
| Web gallery | `web/` | `npm test` (Playwright against the real Swift server) |
| iOS app (SwiftUI, PhotoKit, AVFoundation) | `ios/Gallerybeam` | GitHub Actions build on macOS, then on a device |
