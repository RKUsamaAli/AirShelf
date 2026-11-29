# Building Gallerybeam on your Mac

You need a Mac with **Xcode 15 or newer** (Xcode 16 recommended), an iPhone
on **iOS 15 or newer**, and an Apple ID.

The web gallery is already built and committed in `ios/Gallerybeam/WebClient`,
so you don't need Node.js unless you change the web code.

## 1. One-time setup

Install Homebrew if you don't have it (see https://brew.sh), then install XcodeGen:

```bash
brew install xcodegen
```

## 2. Get the code

```bash
git clone https://github.com/RKUsamaAli/airshelf.git
```

```bash
cd airshelf
```

```bash
git checkout claude/pensive-sagan-59xwgm
```

(Use `main` instead once this work is merged. If you rename the GitHub repository to `gallerybeam`, the old address keeps working.)

## 3. Generate and open the Xcode project

```bash
cd ios
```

```bash
xcodegen
```

```bash
open Gallerybeam.xcodeproj
```

The `.xcodeproj` is generated from `ios/project.yml`, so it isn't committed.
Run `xcodegen` again whenever you pull changes that add or remove files.

Xcode fetches the one dependency (FlyingFox, the HTTP server) the first
time it opens. Wait for "Resolving packages" to finish.

## 4. Signing

1. In Xcode, click the **Gallerybeam** project in the left sidebar, then the **Gallerybeam** target.
2. Open **Signing & Capabilities**.
3. Leave **Automatically manage signing** ticked and pick your **Team** (your Apple ID).
   If none is listed, use Xcode › Settings › Accounts › + to add your Apple ID.
4. If Xcode says the bundle identifier is taken, change it to something unique, such as
   `com.yourname.gallerybeam`.

To skip picking the team each time you regenerate, put your Team ID in
`ios/project.yml` under `DEVELOPMENT_TEAM`. You can find it in Xcode ›
Settings › Accounts.

## 5. Run on your iPhone

1. Connect the iPhone with a cable (or pair it over Wi-Fi in Xcode › Window › Devices).
2. On the iPhone, turn on **Settings › Privacy & Security › Developer Mode** (iOS 16+), then restart when asked.
3. Choose your iPhone in Xcode's device menu at the top and press **Run** (⌘R).
4. The first time, the iPhone may say the developer is untrusted. Open
   **Settings › General › VPN & Device Management**, tap your Apple ID and trust it, then run again.

With a free Apple ID the app works for 7 days, then you run it again from
Xcode. A paid Apple Developer account ($99/year) gives 1-year installs, TestFlight and the App Store.

## 6. Try it

1. On the iPhone, turn on **Settings › Personal Hotspot › Allow Others to Join**.
   Or put the iPhone and the other device on the same Wi-Fi network.
2. Join the hotspot from a laptop or tablet.
3. In Gallerybeam, tap **Start Sharing**, then scan the QR code or type the link
   on the other device.

Personal Hotspot needs a SIM with a plan that allows tethering. Without one,
use the same-Wi-Fi option.

## If something goes wrong

| Problem | Fix |
|---|---|
| `xcodegen: command not found` | Run `brew install xcodegen`, then open a new Terminal window. |
| "No such module 'FlyingFox'" or package errors | File › Packages › Reset Package Caches, then build again. |
| "Signing for Gallerybeam requires a development team" | Step 4. |
| The other device can't open the link | Check it is on the iPhone's hotspot or the same Wi-Fi network, and that Gallerybeam is open on the iPhone with the screen on. Some guest networks block devices from reaching each other. |
| "Couldn't start sharing on port 8080" | Change the port in Gallerybeam › Settings. |
| A build error you can't fix | Copy the first red error from Xcode's Issue navigator (⌘5) and send it to me. |

## Testing checklist (section 14 of the spec)

- [ ] Browsers: Chrome, Safari, Firefox, Edge, Samsung Internet, a smart TV browser
- [ ] Library sizes: about 100, 10,000 and 50,000 items
- [ ] Videos: 4K HEVC, a 1 GB+ file, seeking near the end
- [ ] App in the background and back (sharing resumes with the same link and PIN)
- [ ] Switch apps for over 30 s while sharing: "Sharing paused" notification; reopening resumes
- [ ] Library: open a video, AirPlay to a TV, lock the phone: it keeps playing
- [ ] Library: Select photos › Slideshow (with and without music), AirPlay, lock the phone
- [ ] Screen Mirroring (or an HDMI cable) while viewing photos: the TV shows the photo full screen
- [ ] Browser: select items › Save offline, lock the phone, view them on the other device
- [ ] Hotspot switched off and on mid-session (the link updates and the browser banner clears)
- [ ] Five devices streaming at once
- [ ] Limited photo access, and access denied
