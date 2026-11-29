# Submitting Gallerybeam to the App Store

Gallerybeam follows Apple's rules for background work:

- **Browser sharing runs while the app is open.** On leaving the app it gets
  the usual ~30 seconds iOS allows (`beginBackgroundTask`), then pauses and
  shows a "Sharing paused" notification. Reopening resumes it.
- **AirPlay playback** (videos and slideshows) uses the "Audio, AirPlay, and
  Picture in Picture" background mode (`UIBackgroundModes: audio`) for its
  real purpose: video playing on a TV keeps going when the phone is locked.
  Nothing plays silently to keep the app alive.
- **Save offline** in the browser copies items to the other device, so it
  doesn't need the phone afterwards.

## Before you submit

| Item | Where |
|---|---|
| Apple Developer Program membership ($99 a year) | developer.apple.com/programs |
| Bundle ID `com.rkusamaali.gallerybeam` registered, app created | App Store Connect › Apps › + |
| Signing team set to your paid team | Xcode › Gallerybeam target › Signing & Capabilities |
| Version and build number | `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION` in `ios/project.yml` |
| Privacy manifest | `ios/Gallerybeam/PrivacyInfo.xcprivacy` (included) |
| Privacy label | App Store Connect › App Privacy: **Data Not Collected** |
| Age rating | 4+ (no objectionable content of its own) |
| Category | Photo & Video |
| Screenshots | 6.9" and 6.5" iPhone, 13" iPad (see `docs/screenshots/` for a start) |
| Privacy policy URL | Required. A short page saying no data is collected or sent anywhere is enough |
| Export compliance | `ITSAppUsesNonExemptEncryption: false` is already set (no encryption) |

Then: Xcode › Product › Archive › Distribute App › App Store Connect.

## App Review notes (paste into "Notes" in App Store Connect)

> Gallerybeam shows the photos and videos on this iPhone to other devices on
> the same Wi-Fi network or the iPhone's Personal Hotspot, in their web
> browser, without uploading anything to the internet. It runs a small local
> web server only while the app is open and sharing is on.
>
> To test with a second device (Mac, iPad or another phone):
> 1. Put both devices on the same Wi-Fi network.
> 2. Open Gallerybeam, allow photo access and local network access, tap Start sharing.
> 3. On the other device, open the address shown (for example http://gb.local)
>    in a browser and enter the PIN shown in the app, or scan the QR code of a
>    connection with the other device's camera.
>
> Without a second device: open the Library tab, tap a video, and use the
> AirPlay button to play it on an Apple TV or AirPlay TV. Select photos and tap
> Slideshow to make a slideshow video and play it the same way.
>
> Background modes: "Audio, AirPlay, and Picture in Picture" is used only so
> that videos and slideshows playing on a TV through AirPlay continue when the
> iPhone is locked. Browser sharing pauses about 30 seconds after the app
> leaves the screen, and the app shows a notification saying so.
>
> Local network: used to accept connections from the user's own devices on the
> same network. Connections from anywhere else are refused.
>
> A demo video is attached.

## Demo video (about 1 minute, record with the screen recorder)

1. Open Gallerybeam, tap **Start sharing**. Show the address and PIN.
2. On a laptop on the same Wi-Fi, open the address, enter the PIN, browse
   photos, open a video. (Film the laptop screen, or record it separately and
   join the clips.)
3. Back on the iPhone: **Library** › tap a video › **AirPlay** › choose a TV.
   Lock the iPhone; show the video still playing on the TV.
4. **Library** › **Select** a few photos › **Slideshow** › **Make slideshow** ›
   AirPlay to the TV.
5. Switch to another app for a minute: show the "Sharing paused" notification,
   then reopen Gallerybeam and show the laptop reconnecting.

Upload it to the "App Review Information" attachment, or share an unlisted link in the notes.

## Common rejection reasons, and the answers

| Reason | Answer |
|---|---|
| 2.1 "We couldn't test the app" | The review notes and demo video above. |
| 2.5.4 background mode not used for its purpose | Audio mode is only for AirPlay video and slideshow playback; point to steps 3–4 of the video. |
| 5.1.1 permission explanations | Photos and local network explanations are set in `ios/project.yml`. |
| 4.2 minimum functionality | Browser sharing, connections with their own PIN and item list, AirPlay, slideshows, offline saving. |
