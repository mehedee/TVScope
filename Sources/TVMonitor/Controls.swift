import UniformTypeIdentifiers
import SwiftUI

struct RemoteButton: View {
    @EnvironmentObject var m: Monitor
    let key: RemoteKey
    var size: CGFloat = 46
    var label: String?
    var body: some View {
        Button { m.press(key) } label: {
            VStack(spacing: 2) {
                Image(systemName: key.symbol).font(.system(size: size * 0.36, weight: .semibold))
                if let label { Text(label).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary) }
            }
            .frame(width: size, height: size)
            .background(.thinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .disabled(!m.online)
        .help(String(describing: key))
    }
}

struct RemoteView: View {
    @EnvironmentObject var m: Monitor
    @State var text = ""
    @State var captured = false
    @State var fullWindow = false
    @FocusState var focused: Bool
    var body: some View {
        if fullWindow {
            TrackpadPanel(captured: $captured, tall: true) { fullWindow = false }
        } else {
            HStack(alignment: .top, spacing: 24) {
                VStack(spacing: 16) {
                    remote
                    TransportStatus()
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        TrackpadPanel(captured: $captured, tall: false) { fullWindow = true }
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(title: "Type on the TV", symbol: "character.cursor.ibeam")
                            Text("Select a search box on the TV first. Letters, numbers, spaces and . , @ - _ are sent.").font(.caption).foregroundStyle(.secondary)
                            HStack {
                                TextField("Search text", text: $text).textFieldStyle(.roundedBorder).onSubmit { m.type(text); text = "" }
                                Button("Send") { m.type(text); text = "" }.disabled(text.isEmpty || !m.online)
                            }
                        }.card()
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(title: "Keyboard control", symbol: "keyboard")
                            Text("Click the remote, then use the arrow keys, Return for OK, Esc for Back, Space for play/pause, H for Home, M for mute and +/− for volume. Anywhere in the app: ⌃⌘ + arrows, Return, Delete, H, Space, +/−.").font(.callout).foregroundStyle(.secondary)
                        }.card()
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(title: "Open on TV", symbol: "arrow.up.forward.app")
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                                ForEach([Screen.settings, .picture, .sound, .wifi, .apps, .remote].filter { $0 != .remote || m.report.isSony }) { s in
                                    Button { m.open(s) } label: { Label(s.title, systemImage: s.symbol).frame(maxWidth: .infinity, alignment: .leading) }
                                }
                            }
                        }.card()
                    }.padding(.bottom, 20)
                }.frame(maxWidth: 560)
            }
        }
    }

    var remote: some View {
        VStack(spacing: 18) {
            HStack(spacing: 26) {
                RemoteButton(key: .settings, size: 40, label: nil)
                RemoteButton(key: .source, size: 40, label: nil)
                RemoteButton(key: .sleep, size: 40, label: nil)
            }
            ZStack {
                Circle().fill(.thinMaterial).frame(width: 200, height: 200).overlay(Circle().strokeBorder(.white.opacity(0.1)))
                VStack(spacing: 6) {
                    RemoteButton(key: .up, size: 50)
                    HStack(spacing: 6) {
                        RemoteButton(key: .left, size: 50)
                        Button { m.press(.ok) } label: {
                            Text("OK").font(.headline).frame(width: 64, height: 64)
                                .background(LinearGradient(colors: [Tint.cpu, Tint.memory], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                                .foregroundStyle(.white)
                        }.buttonStyle(.plain).disabled(!m.online)
                        RemoteButton(key: .right, size: 50)
                    }
                    RemoteButton(key: .down, size: 50)
                }
            }
            HStack(spacing: 26) {
                RemoteButton(key: .back, label: nil)
                RemoteButton(key: .home, label: nil)
                RemoteButton(key: .mute, label: nil)
            }
            HStack(spacing: 30) {
                VStack(spacing: 8) { RemoteButton(key: .volumeUp); Text("VOL").font(.caption2).foregroundStyle(.secondary); RemoteButton(key: .volumeDown) }
                VStack(spacing: 8) {
                    HStack(spacing: 8) { RemoteButton(key: .rewind, size: 40); RemoteButton(key: .play, size: 40); RemoteButton(key: .pause, size: 40); RemoteButton(key: .forward, size: 40) }
                }
                VStack(spacing: 8) { RemoteButton(key: .channelUp); Text("CH").font(.caption2).foregroundStyle(.secondary); RemoteButton(key: .channelDown) }
            }
        }
        .padding(26)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 40, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 40, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .focusable().focused($focused).focusEffectDisabled()
        .onKeyPress { press in
            let map: [KeyEquivalent: RemoteKey] = [.upArrow: .up, .downArrow: .down, .leftArrow: .left, .rightArrow: .right, .return: .ok, .escape: .back, .delete: .back, .space: .play]
            if let key = map[press.key] { m.press(key); return .handled }
            if press.characters == "h" { m.press(.home); return .handled }
            if press.characters == "m" { m.press(.mute); return .handled }
            if press.characters == "+" || press.characters == "=" { m.press(.volumeUp); return .handled }
            if press.characters == "-" { m.press(.volumeDown); return .handled }
            return .ignored
        }
        .onAppear { focused = true }
    }
}

/// Which transport carries key presses, its measured latency, and Google TV Remote pairing.
struct TransportStatus: View {
    @EnvironmentObject var m: Monitor
    var body: some View { TransportStatusBody(remote: m.remote) }
}
struct TransportStatusBody: View {
    @EnvironmentObject var m: Monitor
    @ObservedObject var remote: RemoteRouter
    @AppStorage("remoteTransport") var transport = RemoteRouter.Transport.auto.rawValue
    @State var pairing: GooglePairing?
    @State var code = ""
    @State var message = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(remote.active, systemImage: remote.active == "ADB" ? "cable.connector" : "dot.radiowaves.right").font(.callout.weight(.semibold))
                Spacer()
                if let ms = remote.latency { Text("\(Int(ms.rounded())) ms / key").font(.caption.monospacedDigit()).foregroundStyle(ms < 40 ? Tint.good : ms < 120 ? Tint.warn : Tint.bad) }
            }
            Picker("Send keys with", selection: $transport) { ForEach(RemoteRouter.Transport.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                .onChange(of: transport) { _, _ in remote.google?.close(); remote.google = nil; remote.connectGoogle() }
            if transport != RemoteRouter.Transport.adb.rawValue, let host = m.host {
                if GoogleRemote.isPaired(host: host) {
                    HStack {
                        Text(remote.google?.ready == true ? "Paired and connected." : "Paired.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Reconnect") { remote.google?.close(); remote.google = nil; remote.connectGoogle() }.controlSize(.small)
                    }
                } else if pairing == nil {
                    Button("Pair Google TV Remote…") {
                        let session = GooglePairing(host: host)
                        pairing = session; message = "Look at the TV for a code…"
                        Task { do { try await session.start(); message = "Enter the 6-character code shown on the TV." } catch { message = error.localizedDescription; pairing = nil } }
                    }.disabled(!m.online)
                } else {
                    HStack {
                        TextField("Code on TV", text: $code).textFieldStyle(.roundedBorder).frame(width: 120).font(.body.monospaced())
                        Button("Pair") {
                            let value = code; code = ""
                            Task {
                                do { try await pairing?.finish(code: value); pairing = nil; message = "Paired."; remote.connectGoogle() }
                                catch { message = error.localizedDescription }
                            }
                        }.buttonStyle(.borderedProminent).disabled(code.count != 6)
                        Button("Cancel") { pairing?.cancel(); pairing = nil; message = "" }
                    }
                }
                if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
            }
            Text((RemoteRouter.Transport(rawValue: transport) ?? .auto).detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 330).card()
    }
}

/// Trackpad area: move to navigate, click for OK, hold for long-press, right-click for Back,
/// two-finger scroll moves focus, pinch or rotate for volume, two-finger double-tap for Home.
struct TrackpadPanel: View {
    @EnvironmentObject var m: Monitor
    @Binding var captured: Bool
    let tall: Bool
    let toggle: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle(title: "Trackpad", symbol: "hand.point.up.left")
                Spacer()
                Button { toggle() } label: { Label(tall ? "Exit full window" : "Full window", systemImage: tall ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }.controlSize(.small)
            }
            ZStack {
                TrackpadSurface(m: m, captured: $captured)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(captured ? Tint.cpu.opacity(0.10) : Color.secondary.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(captured ? Tint.cpu.opacity(0.6) : .white.opacity(0.08), lineWidth: captured ? 2 : 1))
                KeyFlash(remote: m.remote).allowsHitTesting(false)
                if !captured {
                    VStack(spacing: 6) {
                        Image(systemName: "cursorarrow.click.2").font(.largeTitle).foregroundStyle(.secondary)
                        Text("Click to control the TV").font(.headline)
                        Text("Move to navigate · click = OK · hold = long press · right-click = Back\nTwo-finger scroll moves focus · pinch = volume · Esc releases the pointer").font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }.allowsHitTesting(false)
                }
            }
            .frame(minHeight: tall ? 420 : 220).frame(maxHeight: tall ? .infinity : 240)
            .disabled(!m.online)
        }.card()
    }
}

/// A brief arrow or symbol showing which key was just sent.
struct KeyFlash: View {
    @ObservedObject var remote: RemoteRouter
    @State var visible = false
    var body: some View {
        Image(systemName: remote.flash?.symbol ?? "circle")
            .font(.system(size: 54, weight: .bold)).foregroundStyle(Tint.cpu)
            .opacity(visible ? 0.9 : 0).scaleEffect(visible ? 1 : 0.7)
            .onChange(of: remote.flashID) { _, _ in
                withAnimation(.easeOut(duration: 0.08)) { visible = true }
                withAnimation(.easeIn(duration: 0.35).delay(0.12)) { visible = false }
            }
    }
}

struct PowerView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let r = m.report, tv = m.tv
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 22) {
                    Image(systemName: "power").font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(m.online && r.power == "Awake" ? Tint.good : .secondary)
                        .frame(width: 80, height: 80).background((m.online && r.power == "Awake" ? Tint.good : Color.secondary).opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(m.online ? (r.power == missing ? "On" : r.power) : "Not reachable").font(.title.bold())
                        Text(m.online ? "Up for " + uptime(m.values["Uptime · h"]) + " · " + "\(r.val("power", "Wake Locks: size=")) apps keeping it awake" : "The TV may be in standby or off the network.").foregroundStyle(.secondary)
                    }
                    Spacer()
                }.card()
                HStack(spacing: 14) {
                    action("Wake", "sun.max.fill", Tint.warn, "Turns the screen on. Uses ADB when the TV is still connected, otherwise a Wake-on-LAN packet.") { Task { await m.wake() } }
                    action("Standby", "moon.fill", Tint.cpu, "Turns the screen off like the remote's power button.") { m.pending = .power(.standby) }.disabled(!m.editable)
                    action("Restart", "arrow.clockwise.circle.fill", Tint.bad, "Restarts Android. Useful when the TV feels sluggish.") { m.pending = .power(.reboot) }.disabled(!m.editable)
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: "Remote power capabilities")
                    Row(label: "Wake address saved", value: tv?.wake == nil ? "Not yet" : "Yes", note: "Saved on this Mac only, the first time the TV is seen awake.")
                    if r.isSony { Row(label: "Sony network control apps", value: r["remotes"].isEmpty ? "Not found" : r["remotes"].lines.map { AppInfo.friendlyName($0.replacingOccurrences(of: "package:", with: "")) }.joined(separator: ", ")) }
                    Row(label: "Screen saver after", value: Option.screenOff.label(r.val("options", "screen_off_timeout:")))
                    Row(label: "Android sleep after", value: Option.sleep.label(r.val("options", "sleep_timeout:")))
                    Label(r.isSony ? "For wake to work from standby, turn on Settings → Network & Internet → Remote Start on the TV. Wake-on-LAN over Wi-Fi depends on Sony firmware." : "For wake to work from standby, turn on Wake on LAN (or Network standby) in the TV's network settings. Support over Wi-Fi depends on the TV's firmware.", systemImage: "lightbulb.fill").font(.callout).foregroundStyle(.secondary)
                    Button("Open Network settings on TV") { m.open(.wifi) }.disabled(!m.online)
                }.card()
            }.padding(.bottom, 20)
        }
    }
    func action(_ title: String, _ symbol: String, _ tint: Color, _ detail: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol).font(.title).foregroundStyle(tint)
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading).card(16)
        }.buttonStyle(.plain)
    }
}

struct SettingsView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Each change is checked before and after it runs. The original value is saved on this Mac so you can restore it. Picture modes and calibration stay on the TV.").font(.callout).foregroundStyle(.secondary)
                ForEach(Array(Dictionary(grouping: Option.allCases, by: \.category).sorted { $0.key < $1.key }), id: \.key) { category, options in
                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle(title: category)
                        ForEach(options) { option in SettingRow(option: option); if option != options.last { Divider() } }
                    }.card()
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "More settings on the TV", subtitle: "opens the screen on your TV")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                        ForEach(Screen.allCases.filter { $0 != .remote || m.report.isSony }) { s in
                            Button { m.open(s) } label: { Label(s.title, systemImage: s.symbol).frame(maxWidth: .infinity, alignment: .leading) }.disabled(!m.online)
                        }
                    }
                }.card()
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "Backup & restore", symbol: "externaldrive.badge.timemachine")
                    Text("Save these settings to a file on your Mac, then restore them after a reset, a firmware update or on another TV. Only the values shown on this page are included.").font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Button("Back Up Settings…") { backup() }.disabled(!m.online)
                        Button("Restore from Backup…") { restore() }.disabled(!m.editable)
                    }
                }.card()
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: "Change history", subtitle: "this session")
                    if m.changes.isEmpty { Text("No changes yet.").foregroundStyle(.secondary) }
                    ForEach(m.changes, id: \.self) { Text($0).font(.callout).textSelection(.enabled) }
                }.card()
            }.padding(.bottom, 20)
        }
    }
}

extension SettingsView {
    func backup() {
        let file = SettingsBackup(model: m.report.brandModel, date: Date(), values: SettingsBackup.read(m.report))
        let panel = NSSavePanel(); panel.nameFieldStringValue = "\(m.tv?.name ?? "TV") settings.json"; panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try JSONEncoder.iso.encode(file).write(to: url); m.notice = "Saved \(file.values.count) settings." } catch { m.notice = error.localizedDescription }
    }
    func restore() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let file = try JSONDecoder.iso.decode(SettingsBackup.self, from: Data(contentsOf: url))
            let diff = SettingsBackup.diff(current: SettingsBackup.read(m.report), saved: file.values)
            if diff.isEmpty { m.notice = "This TV already matches the backup." } else { m.pending = .restoreSettings(diff) }
        } catch { m.notice = "That file isn't a TV-Monitor settings backup." }
    }
}

/// A settings backup file: option keys and their values. Unknown keys and invalid values are ignored on restore.
struct SettingsBackup: Codable {
    var model: String
    var date: Date
    var values: [String: String]
    static func read(_ r: Report) -> [String: String] {
        var out = [String: String]()
        for option in Option.allCases {
            let v = r.val("options", option.rawValue + ":")
            if v != missing, Double(v) != nil { out[option.rawValue] = v }
        }
        return out
    }
    /// Settings whose saved value differs from the TV and is one of the option's allowed choices.
    static func diff(current: [String: String], saved: [String: String]) -> [(Option, String, String)] {
        Option.allCases.compactMap { option in
            guard let want = saved[option.rawValue], let now = current[option.rawValue], Double(want) != Double(now),
                  option.choices.contains(where: { Double($0.0) == Double(want) }) else { return nil }
            return (option, now, want)
        }
    }
}

struct SettingRow: View {
    @EnvironmentObject var m: Monitor
    let option: Option
    var body: some View {
        let current = m.report.val("options", option.rawValue + ":")
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(option.title).fontWeight(.medium)
                Text(option.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let saved = m.actions?.original(option), Double(saved) != Double(current) {
                Button("Restore \(option.label(saved))") { m.pending = .setting(option, current, saved, true) }.buttonStyle(.link).disabled(!m.editable)
            }
            Picker("", selection: Binding(get: { option.choices.first { Double($0.0) == Double(current) }?.0 ?? current }, set: { value in
                if Double(value) != Double(current) { m.pending = .setting(option, current, value, false) }
            })) {
                if !option.choices.contains(where: { Double($0.0) == Double(current) }) { Text(current == missing ? "Not set" : current).tag(current) }
                ForEach(option.choices, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: CGFloat(option.choices.count) * 72)
            .disabled(!m.editable || Double(current) == nil)
        }
    }
}
