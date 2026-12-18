# TV-Monitor 0.2.0

A native macOS app for monitoring and managing an Android TV over ADB. Built and tested with a Sony BRAVIA KD-50X80K (Android 12). Nothing is installed on the TV.

## Install

1. Open `TV-Monitor-0.2.0.dmg` and drag **TV-Monitor** to **Applications**.
2. The build is ad-hoc signed, not notarized. On first launch, right-click the app → **Open**, or allow it in System Settings → Privacy & Security.
3. Allow **Local Network** access when macOS asks. TV-Monitor uses it to find TVs.

ADB is bundled inside the app (`Contents/MacOS/adb`, Android platform-tools 37.0.0, Google-signed; licence notice in `Contents/Resources/ADB-NOTICE.txt`). Android Studio or Homebrew are not required.

## Connect a TV

On the TV: **Settings → System → About → Android TV OS build** (press OK seven times), then **Developer options → USB debugging** (or Wireless debugging). In TV-Monitor, the Devices page lists TVs found by mDNS and a scan of your local /24 on port 5555; pick yours and select **Allow** on the TV. Manual IP and six-digit pairing are also available. Remembered TVs reconnect automatically.

Each TV is identified by a one-way SHA-256 fingerprint of its serial number, so controls never act on a different TV after an IP address change. Controls stay locked until the fingerprint is verified, and it is re-checked before every change.

## What it does

| Area | Pages |
| --- | --- |
| Overview | Dashboard with TV health checks, live CPU/RAM/Wi-Fi/network tiles and charts |
| TV Controls | Virtual remote (keyboard shortcuts, text entry, quick launch), Power (wake, standby, restart), TV Settings |
| Connectivity | Wi-Fi (network name, signal, band/channel, link speed, reliability, ping test), Bluetooth & remotes |
| Performance | CPU (model, cores, per-core charts, I/O wait), Memory (total/available with history, Android memory classes), Processes, Storage |
| Applications | App manager, Disabled Apps (who disabled them, enable/restore, re-disable detection), Free Up Memory |
| Advanced | Sony & Display, System Info, Event Log, All Readings (plain-language values, raw values on demand) |

A menu bar item shows CPU, RAM and Wi-Fi at a glance.

### Safety model

* Every change asks for confirmation, re-verifies the TV identity, re-reads state first, and reads back the result. Refusals by Android are reported as failures.
* **Control level** (Preferences): *Standard* manages only apps you installed; *Advanced* adds stopping system apps and freeing idle system components; *Expert* adds disabling and clearing data of system apps. Core Android, the launcher, keyboard, Play Services and TV settings are always protected.
* **Free Up Memory** uses Android's own memory classes. Only idle (cached) apps are suggested; anything on screen, playing media, providing a service, or core is protected. It runs `am kill`, which only stops background processes. Each run re-checks first and reports measured before/after available memory.
* **Clear cache**: this firmware has no per-app cache-only command, so the app opens the TV's App info screen for that app. **Clear data** is a separate, explicitly destructive action. *Clear all app caches* uses `pm trim-caches`.
* **Disabled apps**: enabling restores the app's interface. It cannot bypass region or subscription checks inside streaming services. Firmware re-disabling is detected and reported.
* TV settings changes save the original value per TV on this Mac and offer **Restore**.
* **Wake** sends `KEYCODE_WAKEUP` while ADB is still reachable, otherwise a Wake-on-LAN packet to the address saved when the TV was last awake. Turn on **Remote Start** on the TV for standby wake.

### Privacy

CSV export contains only numeric readings (no Wi-Fi name, addresses, logs or account data). Event Log shows lifecycle events only; raw log messages are not stored. The wake address and TV list stay in this Mac's preferences.

## Known limits

* Temperature isn't exposed by Sony firmware over ADB; remote battery isn't reported.
* App icons aren't available over ADB; apps get coloured monograms and friendly names for common packages.
* The bundled ADB shares the standard ADB server port (5037) with any other ADB on the Mac; mismatched versions restart each other's server.
* Live power-cycle and destructive actions are covered by simulated tests, not exercised against a real TV.

## Development

```
swift build && swift test                 # unit + native rendering tests (21 views)
TV_LIVE=1 swift test --filter testLive    # read-only tests with one authorized KD-50X80K
Scripts/build.sh                          # dist/TV-Monitor.app (+ bundled adb) and dist/TV-Monitor-0.2.0.dmg
```

`Scripts/build.sh` finds platform-tools in the Homebrew or Android Studio location, or uses `ADB_DIR`. `-startArea "<page name>"` opens a page directly at launch.
