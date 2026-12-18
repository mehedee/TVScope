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
    @FocusState var focused: Bool
    var body: some View {
        HStack(alignment: .top, spacing: 24) {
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

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "Keyboard control", symbol: "keyboard")
                    Text("Click the remote, then use the arrow keys, Return for OK, Esc for Back, Space for play/pause, H for Home, M for mute and +/− for volume.").font(.callout).foregroundStyle(.secondary)
                }.card()
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "Type on the TV", symbol: "character.cursor.ibeam")
                    Text("Select a search box on the TV first. Letters, numbers, spaces and . , @ - _ are sent.").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        TextField("Search text", text: $text).textFieldStyle(.roundedBorder).onSubmit { m.type(text); text = "" }
                        Button("Send") { m.type(text); text = "" }.disabled(text.isEmpty || !m.online)
                    }
                }.card()
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "Quick launch", symbol: "square.grid.2x2")
                    let apps = m.report.apps.filter { $0.launchable && !$0.disabled }.prefix(12)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
                        ForEach(Array(apps)) { app in
                            Button { m.launch(app) } label: {
                                VStack(spacing: 4) { AppTile(name: app.name, package: app.package, size: 40); Text(app.name).font(.caption).lineLimit(1) }
                            }.buttonStyle(.plain)
                        }
                    }
                }.card()
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "Open on TV", symbol: "arrow.up.forward.app")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                        ForEach([Screen.settings, .picture, .sound, .wifi, .apps, .remote]) { s in
                            Button { m.open(s) } label: { Label(s.title, systemImage: s.symbol).frame(maxWidth: .infinity, alignment: .leading) }
                        }
                    }
                }.card()
            }.frame(maxWidth: 520)
        }
    }
}

struct PowerView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let r = m.report, tv = m.current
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
                    Row(label: "Sony network control apps", value: r["remotes"].isEmpty ? "Not found" : r["remotes"].lines.map { AppInfo.friendlyName($0.replacingOccurrences(of: "package:", with: "")) }.joined(separator: ", "))
                    Row(label: "Screen saver after", value: Option.screenOff.label(r.val("options", "screen_off_timeout:")))
                    Row(label: "Android sleep after", value: Option.sleep.label(r.val("options", "sleep_timeout:")))
                    Label("For wake to work from standby, turn on Settings → Network & Internet → Remote Start on the TV. Wake-on-LAN over Wi-Fi depends on Sony firmware.", systemImage: "lightbulb.fill").font(.callout).foregroundStyle(.secondary)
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
                        ForEach(Screen.allCases) { s in
                            Button { m.open(s) } label: { Label(s.title, systemImage: s.symbol).frame(maxWidth: .infinity, alignment: .leading) }.disabled(!m.online)
                        }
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
