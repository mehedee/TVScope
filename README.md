# TVScope 0.5.0

**A native macOS control centre for Android TV and Google TV.** Monitor health, control the TV from your Mac's keyboard and trackpad, play links and files on the big screen, manage apps, free memory, schedule standby, and keep a long-term health history, all over your home network with nothing installed on the TV.

Built and tested with a Sony BRAVIA KD-50X80K (Android 12, Google TV). Works with other Android TV / Google TV sets that allow network debugging: Sony, Hisense (Android/Google TV models), TCL, Philips, Xiaomi, Haier, Sharp, Skyworth, NVIDIA Shield, Chromecast with Google TV and others. VIDAA, Tizen, webOS and Roku TVs are not Android and are not supported.

Upgrading from 0.4.0 or earlier: settings, history and TV pairing carry over. macOS asks again for notification and local network access, **Open at login** has to be turned on again, and any older copy of the app under its previous name should be quit and deleted.

---

## Highlights

| | Feature | What you get |
|---|---|---|
| 📊 | **Live dashboard** | What is playing, a one-line health verdict that opens into the full checklist, CPU, memory, Wi-Fi and storage tiles, and a live activity chart. |
| 🩺 | **Health Timeline** | Per-minute history for 24 hours or 7 days: CPU, memory and Wi-Fi charts with restarts, Wi-Fi drops, crashes, low storage and app updates marked on the timeline. Saves a weekly HTML health report. |
| 🎮 | **Trackpad & keyboard remote** | Click the trackpad area to capture the pointer, then move to navigate, click for OK, hold for long-press, right-click for Back, scroll with two fingers, pinch or rotate for volume, and two-finger double-tap for Home. A full-window mode is available. ⌃⌘ + arrows, Return, Delete, H, Space and ± work from anywhere in the app. |
| ⚡️ | **Fast key delivery** | Keys travel over a persistent ADB shell (about 2× faster than one process per key) or over the **Google TV Remote protocol** after a one-time on-screen code. Bursts are merged and capped so the TV never lags behind your swipes. Live latency is shown per key. |
| 📺 | **Play on TV** | Paste a YouTube link to open it in the YouTube app at the right timestamp. Direct video, audio, picture and **live HLS (.m3u8)** links play through the TV's built-in Cast player or the TV's own video player. Drag a video, song or photo from your Mac to play it on the TV. Includes play, pause, seek and stop controls and recent links. |
| 📦 | **APK install** | Drop an `.apk` on Play on TV to see its package, version, size, whether it's made for TV and its sensitive permissions, then install or update it after confirming. |
| 🚀 | **Launcher** | Search every app on the TV, open it with Return, pin favourites and open App info. |
| ⏰ | **Schedules** | Standby, Wake, Free idle apps or Tune-up at set times and days, per TV. Each run is logged and can notify you. |
| ▶️ | **Now Playing** | Home leads with the app and title on the TV, whether it is playing or paused, and the volume, with play/pause and volume buttons. |
| 🧹 | **Clean Up** | *Tune-up:* one click clears every app's temporary cache, stops idle cached apps, and reports measured memory and storage before and after. |
| 🧠 | **Clean Up: memory** | Uses Android's own memory classes (OOM groups) to suggest only idle apps. Anything on screen, playing media, running a service or core to Android is protected. |
| 🗂 | **App manager** | Friendly names and categories (Your app, Sony/Hisense/TCL… app, System app), sizes (app, data, cache), sources, running state, force stop, clear data, disable/enable, and App info for cache clearing. **Screen time** per app, as counted by Android. The **Disabled** list explains who disabled each app (Sony Select, region filtering…) and notices when firmware disables an app again. Android blocks ADB from enabling apps that a system app turned off; for those it opens App info on the TV instead. **App Updates** lists version changes as they happen. |
| 🎛 | **TV Settings** | Animation speed, font size, sound effects, screen saver, sleep timers and HDMI control (CEC, auto power-off, soundbar audio). Each change is checked before and after, the original value is saved, and **Backup & Restore** saves all settings to a file and restores them later or on another TV. |
| 🔌 | **Power** | Wake (ADB or Wake-on-LAN), standby and restart on the Remote page. System Info shows what the TV supports for remote power-on. |
| 📶 | **Wi-Fi & Network** | Network name, signal bars, band and channel, Wi-Fi standard, link speed, reliability counters, routes and a ping test. |
| 🎧 | **Bluetooth & Remotes** | Paired devices, codecs explained in plain words, connected remotes and input devices (IR, Bluetooth, keyboard). |
| 🖥 | **CPU & Processes, Memory, Storage** | Processor and GPU model, per-core load and clocks, memory split into *apps in use / idle apps / Android & hardware / free*, a calm/light/heavy **memory paging** indicator (a full compressed swap is normal), per-process detail, and the largest apps by app, data and cache size. |
| ✨ | **BRAVIA & Display** | Panel and menu resolution, refresh rate, HDR formats, HDMI/eARC and sound output. On Sony TVs this page is *BRAVIA & Display*, with BRAVIA Sync, model notes and Sony TV app rendering stats. **On other brands, BRAVIA-only items are hidden** and the page becomes *Display & Sound*. |
| 📸 | **Screen Capture** | Screenshot the TV to copy or save, or record 5 s – 3 min of the screen (the file is removed from the TV after copying). |
| 📋 | **System Info, Event Log, All Readings** | Hardware and software summary, recent crashes, freezes and app starts, and every reading with a plain-language explanation next to the raw value. |
| 📺📺 | **Several TVs** | Connect several TVs at once. Switch from the toolbar, sidebar or menu bar. The TV you're viewing updates every few seconds; the others update once a minute. |
| 🔔 | **Menu bar & notifications** | A menu bar glyph with CPU, mini remote, standby/wake and TV switcher. Mac notifications for restarts, lost Wi-Fi, crashes, low storage, schedules and weekly reports (each kind can be turned off and is limited to one every 30 minutes). Keeps watching in the background when the window is closed; optional **Open at login** and hide-from-Dock. |
| 🎹 | **Mac media keys** | Optional: the Mac's play/pause and skip keys control the TV. |
| 🗣 | **Shortcuts & Siri** | *Get TV Status*, *Wake TV*, *Put TV in Standby*, *Press TV Remote Button* and *Play Link on TV* actions, ready in the Shortcuts app. |
| 🎨 | **Native, smooth design** | Seven places in the sidebar with related pages as tabs, a **remote panel** you can keep beside any page (⌥⌘R), and ⌘K to find a page. SwiftUI with Mac glass in the sidebar and toolbar, flat cards, colours checked for contrast in light and dark, a one-line verdict on Home, off-main-thread parsing, light and dark mode, and a *Reduce motion* setting. New app icon, DMG volume icon and a template menu bar glyph. |

---

## Install

1. Run `brew install --cask madebyghost/tap/tvscope`, or download the DMG from the [latest release](https://github.com/mehedee/TVScope/releases/latest) and drag **TVScope** to **Applications**.
2. The app is signed by WorkersLab LLC and notarized by Apple, so it opens normally.
3. Allow **Local Network** access when macOS asks (TVScope uses it to find and talk to TVs), and **Notifications** if you want alerts.

Requires macOS 14 or later on Apple Silicon (arm64).

ADB is bundled inside the app (`Contents/MacOS/adb`, Android platform-tools 37.0.0, Google-signed; licence in `Contents/Resources/ADB-NOTICE.txt`). Android Studio and Homebrew aren't needed.

## Connect a TV

On the TV: **Settings → System → About → Android TV OS build** (press OK seven times), then **Developer options → USB debugging** (or Wireless debugging). In TVScope, **Devices** lists TVs found by mDNS and by a scan of your local network on port 5555. Pick yours and select **Allow** on the TV (tick *Always allow*). A manual IP address and six-digit pairing are also available. Remembered TVs reconnect automatically.

**Optional, faster remote:** on the Remote page choose *Pair Google TV Remote…*. The TV shows a six-character code; type it in. The Mac's remote certificate is stored in your login Keychain.

## Safety model

* **Every change asks first**, re-verifies that it's talking to the same TV, re-reads state, and reads the result back. Android refusals are reported as failures.
* **TV identity:** each TV is recognised by a one-way SHA-256 fingerprint of its serial number (or Android ID when the serial is hidden), so an IP address change never sends controls to the wrong TV.
* **Control level** (Settings → Control): *Standard* manages only apps you installed. *Advanced* adds stopping system apps and freeing idle system components. *Expert* adds disabling and clearing data of system apps. Core Android, the launcher, the keyboard, Play Services and TV settings are always protected.
* **Clean Up** (Tune-up and freeing memory) only stops idle (cached) processes with `am kill`, and clears caches with `pm trim-caches`. App data is never cleared by it.
* **Clear cache** for a single app opens the TV's App info screen, because this firmware has no cache-only shell command. *Clear data* is a separate, clearly destructive action.
* **Schedules** are confirmed when you create them, run without prompting at their time, and are logged.
* **APK installs** show sensitive permissions and need confirmation; only install apps you trust.
* **Play on TV** checks links first: DRM services (Netflix, Prime Video, Disney+ and others) and web pages are explained rather than sent. Local files are shared on a random port and secret path that only the selected TV's address can open, and sharing stops when playback stops.

## Privacy

Everything stays on your Mac and your network. Titles and screen time are only shown live: they are never saved, exported or added to reports. CSV export contains only numeric readings (no network name, addresses, logs or account data). Health history is stored per TV in `~/Library/Application Support/TVScope/`. Weekly reports contain readings and events only, with no addresses or network names. The Event Log shows lifecycle events only; raw log messages are never stored.

## Brand support

| Brand / device | Works | Notes |
|---|---|---|
| Sony BRAVIA (Android / Google TV) | ✅ Full | Tested on KD-50X80K. BRAVIA-only sections shown. |
| Hisense, TCL, Philips, Xiaomi, Haier, Sharp, Skyworth (Android / Google TV models) | ✅ | Brand-neutral pages; vendor apps grouped under the maker's name. |
| Chromecast with Google TV, NVIDIA Shield, other Android TV boxes | ✅ | Same as above. |
| Hisense VIDAA, Samsung Tizen, LG webOS, Roku | ❌ | Not Android; no ADB. |

## Known limits

* Many TVs (including this Sony) don't expose temperature sensors over ADB; the app shows *Not available on this TV* with the indirect heat signs it can see.
* App icons aren't available over ADB; apps get coloured monograms and friendly names for common packages.
* Protected video (DRM) appears black in screenshots and recordings.
* Wake from standby depends on the TV's Remote Start / Wake-on-LAN support, which over Wi-Fi varies by firmware.
* The bundled ADB shares the standard ADB server port (5037) with any other ADB on the Mac; mismatched versions restart each other's server.
* Power cycling, restart, settings restores and APK installs are covered by simulated tests and were not exercised on a real TV.
* The app bundle includes Shortcuts metadata (5 actions, generated by `Scripts/build.sh`), but the actions haven't yet been tested in the Shortcuts app.

## Development

```
swift build && swift test                                   # unit, feature and native rendering tests
TV_LIVE=1 swift test --filter testLive                      # read-only tests against one authorized TV
TV_LIVE_INTERACTIVE=1 swift test --filter LiveInteractive   # navigation keys, capture and short test media
TV_LIVE_PAIR=1 TVM_CODE_FILE=<file> swift test --filter LivePairing   # Google TV Remote pairing (code typed into the file)
Scripts/build.sh                                            # dist/TVScope.app (+ bundled adb, App Intents metadata) and the DMG
```

`Scripts/build.sh` finds platform-tools in the Homebrew or Android Studio location, or uses `ADB_DIR`. It also extracts App Intents metadata with `appintentsmetadataprocessor`, which SwiftPM doesn't run on its own. `-startArea "<page name>"` opens a page directly at launch.

## License

[MIT](LICENSE). The bundled Android Debug Bridge (adb) has its own licence, included in the app as `ADB-NOTICE.txt`.
