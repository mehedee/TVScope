import SwiftUI

/// TV-Monitor ▸ Settings… (⌘,)
struct SettingsWindow: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            RemoteSettings().tabItem { Label("Remote", systemImage: "av.remote") }
            PlaySettings().tabItem { Label("Play", systemImage: "play.tv") }
            AlertSettings().tabItem { Label("Alerts", systemImage: "bell.badge") }
            ControlSettings().tabItem { Label("Control", systemImage: "lock.shield") }
        }
        .frame(width: 560, height: 470)
    }
}

struct GeneralSettings: View {
    @EnvironmentObject var fleet: Fleet
    @AppStorage("reduceMotion") var reduceMotion = false
    @AppStorage("menuBarCPU") var menuBarCPU = true
    @AppStorage("hideDockWhenClosed") var hideDock = false
    @AppStorage("weeklyReport") var weekly = true
    @State var login = Fleet.loginItemEnabled
    @State var error = ""
    var body: some View {
        Form {
            Section("Sampling") {
                Picker("Refresh every", selection: $fleet.interval) { ForEach([2, 3, 5, 10, 30], id: \.self) { Text("\($0) seconds").tag($0) } }
                Text("Applies to the TV you are looking at. Other TVs, and all TVs while the window is closed, are read once a minute.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Background") {
                Toggle("Open at login", isOn: $login).onChange(of: login) { _, on in
                    do { try Fleet.setLoginItem(on); error = "" } catch { self.error = error.localizedDescription; login = Fleet.loginItemEnabled }
                }
                Toggle("Hide from the Dock when the window is closed", isOn: $hideDock)
                Toggle("Show CPU in the menu bar", isOn: $menuBarCPU)
                Toggle("Save a weekly health report", isOn: $weekly)
                if !error.isEmpty { Text(error).font(.caption).foregroundStyle(Tint.bad) }
            }
            Section("Appearance") {
                Toggle("Reduce motion", isOn: $reduceMotion)
                Text("Stops the live glow and pulse animations. macOS Reduce motion is also respected.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Data") {
                Button("Show Health Data in Finder") { if let dir = HealthStore.folder { NSWorkspace.shared.open(dir) } }
            }
        }.formStyle(.grouped)
    }
}

struct RemoteSettings: View {
    @EnvironmentObject var fleet: Fleet
    @AppStorage("remoteTransport") var transport = RemoteRouter.Transport.auto.rawValue
    @AppStorage("padSensitivity") var sensitivity = 0.5
    @AppStorage("padInvertScroll") var invert = false
    @AppStorage("padPinchVolume") var pinch = true
    @AppStorage("padTwoFingerTapHome") var doubleTap = true
    @AppStorage("mediaKeys") var mediaKeys = false
    @State var paired = RemoteCredential.load() != nil
    var body: some View {
        Form {
            Section("Transport") {
                Picker("Send keys with", selection: $transport) { ForEach(RemoteRouter.Transport.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                Text((RemoteRouter.Transport(rawValue: transport) ?? .auto).detail).font(.caption).foregroundStyle(.secondary)
                if paired {
                    Button("Forget Google TV Remote Pairing", role: .destructive) {
                        for m in fleet.monitors { m.remote.google?.close(); m.remote.google = nil }
                        RemoteCredential.remove(); paired = false
                    }
                    Text("The Mac's remote certificate is stored in your login Keychain as “TV-Monitor Google TV Remote”.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Trackpad") {
                HStack { Text("Pointer speed"); Slider(value: $sensitivity, in: 0...1) { EmptyView() } minimumValueLabel: { Text("Slow") } maximumValueLabel: { Text("Fast") } }
                Toggle("Reverse two-finger scroll direction", isOn: $invert)
                Toggle("Pinch or rotate to change volume", isOn: $pinch)
                Toggle("Two-finger double-tap goes Home", isOn: $doubleTap)
                Text("Click = OK · hold = long press · right-click = Back · middle-click or swipe up = Home · swipe sideways = Back · Esc releases the pointer.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Media keys") {
                Toggle("Mac play/pause and skip keys control the TV", isOn: $mediaKeys).onChange(of: mediaKeys) { _, on in MediaKeys.shared.apply(on) }
                Text("While on, those keys go to the TV instead of Music or other Mac apps.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}

struct PlaySettings: View {
    @AppStorage("playerPreference") var preference = PlayerPreference.automatic.rawValue
    var body: some View {
        Form {
            Section("Links and files") {
                Picker("Play with", selection: $preference) { ForEach(PlayerPreference.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                Text("Automatic: YouTube links open the YouTube app; live streams and other media use the TV's Cast player when it has one, otherwise the TV's own video player.").font(.caption).foregroundStyle(.secondary)
                Text("Streaming services that use DRM (Netflix, Prime Video, Disney+ and others) can't be played from links. Open their apps on the TV instead.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Privacy") {
                Text("Local files are shared on a random port with a random secret path. Only the selected TV's address can connect, and sharing stops when you press Stop or disconnect.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}

struct AlertSettings: View {
    @AppStorage("notify.restart") var restart = true
    @AppStorage("notify.wifi") var wifi = true
    @AppStorage("notify.crash") var crash = true
    @AppStorage("notify.storage") var storage = true
    @AppStorage("notify.schedule") var schedule = true
    @AppStorage("notify.report") var report = true
    @AppStorage("notifyStorageGB") var storageGB = 0.5
    var body: some View {
        Form {
            Section("Warnings in the window") {
                ForEach(["CPU", "Memory", "Wi-Fi"], id: \.self) { Threshold(key: $0) }
            }
            Section("Mac notifications") {
                Toggle("TV restarted", isOn: $restart)
                Toggle("TV lost Wi-Fi", isOn: $wifi)
                Toggle("An app crashed or froze", isOn: $crash)
                Toggle("Storage is low", isOn: $storage)
                Stepper("Low storage below \(fmt(storageGB, " GB", 1))", value: $storageGB, in: 0.2...4, step: 0.1).disabled(!storage)
                Toggle("Schedule ran", isOn: $schedule)
                Toggle("Weekly report saved", isOn: $report)
                Text("At most one notification of each kind every 30 minutes.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}

struct ControlSettings: View {
    @AppStorage("controlLevel") var level = ControlLevel.standard.rawValue
    var body: some View {
        Form {
            Section("Control level") {
                Picker("Control level", selection: $level) { ForEach(ControlLevel.allCases) { Text($0.rawValue).tag($0.rawValue) } }.pickerStyle(.segmented)
                Text((ControlLevel(rawValue: level) ?? .standard).detail).foregroundStyle(.secondary)
            }
            Section("Safety") {
                Text("Every change asks first, re-checks that it is talking to the same TV, and reads the value back afterwards. Original settings are saved on this Mac so they can be restored.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}
