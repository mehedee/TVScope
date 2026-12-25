import SwiftUI
import Charts

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Closing the window keeps TVScope in the menu bar, still watching in the background.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationDidFinishLaunching(_ notification: Notification) {
        if UserDefaults.standard.bool(forKey: "notificationsAsked") == false, Bundle.main.bundlePath.hasSuffix(".app") {
            UserDefaults.standard.set(true, forKey: "notificationsAsked")
            Notifier.requestAccess()
        }
        MainActor.assumeIsolated { MediaKeys.shared.apply(UserDefaults.standard.bool(forKey: "mediaKeys")) }
    }
}

@main struct TVApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var fleet = Fleet.shared
    init() {
        // Before anything reads a setting.
        if Bundle.main.bundleIdentifier == "local.mehedee.TVScope" {
            OldName.copySettings(from: UserDefaults.standard.persistentDomain(forName: OldName.bundleID), to: .standard)
        }
    }
    var body: some Scene {
        Window("TVScope", id: "monitor") {
            Root().environmentObject(fleet).frame(minWidth: 1060, minHeight: 700)
                .task { await fleet.list(auto: true) }
        }
        .defaultSize(width: 1300, height: 860)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands { NavigationCommands(); RemoteCommands(fleet: fleet) }
        Settings { SettingsWindow().environmentObject(fleet) }
        MenuBarExtra {
            MenuBarPanel().environmentObject(fleet)
        } label: {
            MenuBarLabel(fleet: fleet)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var fleet: Fleet
    var body: some View {
        MenuBarLabelContent(m: fleet.current)
    }
}
struct MenuBarLabelContent: View {
    @ObservedObject var m: Monitor
    @AppStorage("menuBarCPU") var showCPU = true
    var body: some View {
        if let glyph = MenuGlyph.image {
            HStack(spacing: 3) {
                Image(nsImage: glyph)
                if showCPU, m.online, let cpu = m.values["CPU"] { Text("\(Int(cpu))%").monospacedDigit() }
            }
        } else {
            Label(m.online ? "\(Int(m.values["CPU"] ?? 0))%" : "TV", systemImage: m.online ? "tv" : "tv")
        }
    }
}

/// Menu bar template glyph drawn in code: the app icon in one colour, a lens on a TV screen.
enum MenuGlyph {
    static let image: NSImage? = {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { rect in
            NSColor.black.setStroke(); NSColor.black.setFill()
            let panel = NSBezierPath(roundedRect: NSRect(x: 1, y: 4, width: 16, height: 11), xRadius: 2, yRadius: 2)
            panel.lineWidth = 1.5; panel.stroke()
            let stand = NSBezierPath(roundedRect: NSRect(x: 6, y: 0.5, width: 6, height: 1.6), xRadius: 0.8, yRadius: 0.8); stand.fill()
            let neck = NSBezierPath(rect: NSRect(x: 8.4, y: 1.5, width: 1.2, height: 2.5)); neck.fill()
            let lens = NSBezierPath(ovalIn: NSRect(x: 6, y: 6.5, width: 6, height: 6)); lens.lineWidth = 1.4; lens.stroke()
            NSBezierPath(ovalIn: NSRect(x: 8.1, y: 8.6, width: 1.8, height: 1.8)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}

/// Keyboard control of the selected TV from anywhere in the app (⌃⌘ + key).
struct RemoteCommands: Commands {
    @ObservedObject var fleet: Fleet
    var body: some Commands {
        CommandMenu("TV") {
            Group {
                Button("Up") { fleet.current.press(.up) }.keyboardShortcut(.upArrow, modifiers: [.control, .command])
                Button("Down") { fleet.current.press(.down) }.keyboardShortcut(.downArrow, modifiers: [.control, .command])
                Button("Left") { fleet.current.press(.left) }.keyboardShortcut(.leftArrow, modifiers: [.control, .command])
                Button("Right") { fleet.current.press(.right) }.keyboardShortcut(.rightArrow, modifiers: [.control, .command])
                Button("OK") { fleet.current.press(.ok) }.keyboardShortcut(.return, modifiers: [.control, .command])
                Button("Back") { fleet.current.press(.back) }.keyboardShortcut(.delete, modifiers: [.control, .command])
                Button("Home") { fleet.current.press(.home) }.keyboardShortcut("h", modifiers: [.control, .command])
            }
            Divider()
            Group {
                Button("Play / Pause") { fleet.current.press(.play) }.keyboardShortcut(.space, modifiers: [.control, .command])
                Button("Volume Up") { fleet.current.press(.volumeUp) }.keyboardShortcut("=", modifiers: [.control, .command])
                Button("Volume Down") { fleet.current.press(.volumeDown) }.keyboardShortcut("-", modifiers: [.control, .command])
                Button("Mute") { fleet.current.press(.mute) }.keyboardShortcut("m", modifiers: [.control, .command])
            }
            Divider()
            Button("Refresh Readings") { fleet.current.refresh = true }.keyboardShortcut("r", modifiers: [.command])
            Button("Wake TV") { Task { await fleet.current.wake() } }
        }
    }
}

/// Window root: tracks visibility for background sampling and shows the selected TV.
struct Root: View {
    @EnvironmentObject var fleet: Fleet
    /// `-startArea "Clean Up"` opens a page directly (used for screenshots and support).
    @State var nav = Navigation(area: Area.named(UserDefaults.standard.string(forKey: "startArea") ?? "") ?? .dashboard)
    @AppStorage("hideDockWhenClosed") var hideDock = false
    @AppStorage("reduceMotion") var reduceMotion = false
    @Environment(\.accessibilityReduceMotion) var systemReduceMotion
    var body: some View {
        Shell(nav: $nav)
            .environmentObject(fleet.current)
            .id(fleet.current.id)
            .focusedSceneValue(\.navigation, $nav)
            .calm(reduceMotion || systemReduceMotion)
            .onAppear {
                fleet.windowVisible = true
                NSApp.setActivationPolicy(.regular)
            }
            .onDisappear {
                fleet.windowVisible = false
                if hideDock { NSApp.setActivationPolicy(.accessory) }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in fleet.windowVisible = false }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didUnhideNotification)) { _ in fleet.windowVisible = true }
    }
}

struct Shell: View {
    @EnvironmentObject var m: Monitor
    @EnvironmentObject var fleet: Fleet
    @Binding var nav: Navigation
    @AppStorage("remotePanel") var remotePanel = true
    @AppStorage("reduceMotion") var reduceMotion = false
    @Environment(\.accessibilityReduceMotion) var systemReduceMotion
    private var still: Bool { reduceMotion || systemReduceMotion }
    @State var configuring = false
    var ready: Bool { nav.area != .devices && !m.history.isEmpty }
    /// The Remote page already has the full remote, and Setup has no TV to control.
    var canShowRemote: Bool { ready && nav.area != .remote }
    /// Everything `frame` reads directly, so live samples don't rebuild the sidebar, toolbar and tabs.
    private struct FrameState: Equatable {
        let area: Area?, ready, notice, online, paused, canExport, remotePanel, still: Bool
        let updates, monitors: Int, subtitle: String
    }
    private var frameState: FrameState {
        FrameState(area: nav.area, ready: ready, notice: !m.notice.isEmpty, online: m.online, paused: m.paused, canExport: !m.session.isEmpty, remotePanel: remotePanel, still: still,
                   updates: m.badge(.updates), monitors: fleet.monitors.count, subtitle: m.history.isEmpty ? "" : m.tv?.name ?? m.report.brandModel)
    }
    private func frame(_ state: FrameState) -> some View {
        let area = nav.area ?? .dashboard
        return NavigationSplitView {
            List(selection: Binding(get: { nav.area?.place }, set: { if let place = $0 { nav.open(place) } })) {
                ForEach(Place.allCases) { place in
                    Label(place.rawValue, systemImage: place.icon).tag(place)
                        .badge(place == .apps ? state.updates : 0)
                        .help("\(place.rawValue) (⌘\(String(place.shortcut.character)))")
                }.listItemTint(.monochrome)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 196, max: 240)
            .safeAreaInset(edge: .bottom) { DeviceChip(area: $nav.area) }
        } detail: {
            VStack(spacing: 0) {
                if ready { StatusStrip() }
                if state.notice { Notice() }
                if ready, let place = area.place, place.areas.count > 1 {
                    PlaceTabs(area: $nav.area, place: place).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.top, 12)
                }
                PageHost(page: ready ? area : .devices, panel: remotePanel && canShowRemote, animated: !still) {
                    Group { if ready { page(area) } else { Setup() } }
                        .padding(.horizontal, 24).padding(.vertical, 16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .id(ready ? area : .devices)
                        .calm(still).environment(\.turningPage, true).environmentObject(m).environmentObject(fleet)
                }
            }
            .background { PageBackground().ignoresSafeArea() }
            .navigationTitle(ready ? area.place?.rawValue ?? area.rawValue : Area.devices.rawValue)
            .navigationSubtitle(state.subtitle)
            .toolbar { tools }
            // Only a hide is taken back from the system: a show can arrive late and undo a quick toggle.
            .inspector(isPresented: Binding(get: { remotePanel && canShowRemote }, set: { if canShowRemote && !$0 { remotePanel = false } })) {
                RemotePanel(area: $nav.area).inspectorColumnWidth(min: 236, ideal: 244, max: 280)
            }
        }
    }
    var body: some View {
        let state = frameState
        Steady(value: state) { frame(state) }.equatable()
        .overlay { if nav.finding { PageFinder(nav: $nav).transition(.opacity) } }
        .animation(.smooth(duration: 0.15), value: nav.finding)
        .sheet(isPresented: $configuring) { Preferences().environmentObject(m).environmentObject(fleet) }
        .confirmationDialog(m.pending?.title ?? "", isPresented: Binding(get: { m.pending != nil }, set: { if !$0 { m.pending = nil } }), titleVisibility: .visible, presenting: m.pending) { change in
            Button(change.destructive ? "Continue" : "Apply", role: change.destructive ? .destructive : nil) { Task { await m.perform(change) } }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            Text(change.warning + "\n\nTV: " + (m.tv?.name.appending(" · ") ?? "") + m.report.brandModel + " · verified before running")
        }
        .onChange(of: m.profile) { old, new in if old == nil && new != nil && nav.area == .devices { nav.area = .dashboard } }
    }

    @ToolbarContentBuilder var tools: some ToolbarContent {
        ToolbarItemGroup {
            if fleet.monitors.count > 1 { TVSwitcher() }
            if m.online {
                Button { m.paused.toggle(); m.refresh = true } label: { Label(m.paused ? "Resume" : "Pause", systemImage: m.paused ? "play" : "pause") }
                    .keyboardShortcut("p").help(m.paused ? "Resume live updates (⌘P)" : "Pause live updates (⌘P)")
                Button { m.refresh = true } label: { Label("Refresh", systemImage: "arrow.clockwise") }.help("Refresh now (⌘R)")
                Button { m.export() } label: { Label("Export CSV", systemImage: "square.and.arrow.up") }.disabled(m.session.isEmpty).help("Export this session as CSV")
                Button { configuring = true } label: { Label("Preferences", systemImage: "gearshape") }.help("Name, alerts and control level for this TV")
            }
        }
        if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
        ToolbarItemGroup {
            Button { nav.finding = true } label: { Label("Find Page", systemImage: "magnifyingglass") }.help("Find a page (⌘K)")
            if canShowRemote {
                Toggle(isOn: $remotePanel) { Label("Remote", systemImage: "av.remote") }.help(remotePanel ? "Hide the remote (⌥⌘R)" : "Show the remote (⌥⌘R)")
            }
        }
    }

    @ViewBuilder func page(_ area: Area) -> some View {
        switch area {
        case .dashboard: Dashboard(area: $nav.area)
        case .health: HealthView()
        case .remote: RemoteView()
        case .play: PlayView()
        case .launcher: LauncherView()
        case .settings: SettingsView()
        case .schedules: SchedulesView()
        case .wifi: WiFiView()
        case .bluetooth: BluetoothView()
        case .cpu: CPUView()
        case .memory: MemoryView(area: $nav.area)
        case .storage: StorageView()
        case .apps: AppsView()
        case .updates: UpdatesView()
        case .cleanUp: CleanUpView()
        case .display: DisplayView()
        case .capture: CaptureView()
        case .system: SystemView()
        case .events: EventsView()
        case .metrics: ReadingsView()
        case .devices: Setup()
        }
    }
}

struct TVSwitcher: View {
    @EnvironmentObject var fleet: Fleet
    var body: some View {
        Picker("TV", selection: Binding(get: { fleet.current.id }, set: { fleet.selectedID = $0 })) {
            ForEach(fleet.monitors) { tv in TVName(m: tv).tag(tv.id) }
        }
        .pickerStyle(.menu).frame(width: 200).help("Switch between connected TVs")
    }
}
struct TVName: View {
    @ObservedObject var m: Monitor
    var body: some View { Text((m.online ? "● " : "○ ") + (m.tv?.name ?? m.report.brandModel)) }
}

struct Notice: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: m.busy ? "hourglass" : "info.circle").foregroundStyle(Tint.cpu)
            Text(m.notice).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss") { m.notice = "" }.buttonStyle(.borderless)
        }
        .padding(12).background(Tint.cpu.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 24).padding(.top, 10)
    }
}

/// Answers "is my TV OK?": one line when it is, and only the checks that need attention when it isn't.
struct Hero: View {
    @EnvironmentObject var m: Monitor
    @Binding var area: Area?
    @State private var showAll = false
    var body: some View {
        let checks = m.healthChecks, summary = HealthCheck.summary(checks, online: m.online)
        let waiting = !checks.contains { $0.state != .unknown }
        let shown = showAll ? checks : waiting ? [] : checks.filter { $0.state != .good }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: summary.state.symbol).font(.title).foregroundStyle(summary.state.color).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.title).font(.headline)
                    Text(m.report.brandModel).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(showAll ? "Hide checks" : "Show all checks") { showAll.toggle() }.buttonStyle(.link)
            }
            ForEach(shown) { check in
                Button {
                    if let filter = check.appFilter { m.appFilter = filter }
                    area = check.area
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: check.state.symbol).foregroundStyle(check.state.color).font(.title3)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(check.title).fontWeight(.medium)
                            Text(check.detail.dashed).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.card()
        HStack(spacing: 10) {
            Button { m.pending = .power(.standby) } label: { Label("Standby", systemImage: "moon") }.disabled(!m.editable)
            Button { area = .play } label: { Label("Play a link", systemImage: "link") }
            Button { area = .cleanUp } label: { Label("Clean Up", systemImage: "wand.and.sparkles") }
            Spacer(minLength: 0)
            if m.online { Text("Updated \(m.report.sample.time, style: .time)").font(.caption).foregroundStyle(.secondary).monospacedDigit() }
        }.controlSize(.large)
    }
}

/// Only what needs attention: hidden on every page while the TV is live and unlocked with no alerts.
struct StatusStrip: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let locked = m.profile == nil && m.online
        if !m.online || m.paused || locked || !m.alerts.isEmpty {
            HStack(spacing: 8) {
                if !m.online {
                    Pill(text: "Offline", color: Tint.bad, symbol: "wifi.slash")
                    Text("Showing readings from \(m.report.sample.time, style: .time)").font(.caption).foregroundStyle(.secondary)
                } else if m.paused { Pill(text: "Live updates paused", color: Tint.warn, symbol: "pause.fill") }
                if locked { Pill(text: "Controls locked", color: Tint.warn, symbol: "lock") }
                if !m.alerts.isEmpty { Pill(text: m.alerts.joined(separator: " · "), color: Tint.warn, symbol: "exclamationmark.triangle.fill") }
                Spacer()
            }.padding(.horizontal, 24).padding(.top, 14)
        }
    }
}

struct DeviceChip: View {
    @EnvironmentObject var m: Monitor
    @EnvironmentObject var fleet: Fleet
    @Binding var area: Area?
    var body: some View {
        VStack(spacing: 6) {
            if fleet.monitors.count > 1 {
                ForEach(fleet.monitors.filter { $0.id != m.id }) { other in
                    Button { fleet.select(other) } label: { OtherTV(m: other) }.buttonStyle(.plain)
                }
            }
            Button { area = .devices } label: {
                HStack(spacing: 10) {
                    Circle().fill(m.online ? (m.paused ? Tint.warn : Tint.good) : Tint.bad).frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.tv?.name ?? (m.report.model == missing ? "Choose a TV" : m.report.model)).font(.callout.weight(.semibold)).lineLimit(1)
                        Text(m.online ? m.status : "Devices & setup").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain)
        }.padding(10)
    }
}
struct OtherTV: View {
    @ObservedObject var m: Monitor
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(m.online ? Tint.good : Tint.bad).frame(width: 7, height: 7)
            Text(m.tv?.name ?? m.report.brandModel).font(.caption).lineLimit(1)
            Spacer()
            if m.online { Text(fmt(m.values["CPU"], "%", 0)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
        .help("Switch to this TV")
    }
}

struct MenuBarPanel: View {
    @EnvironmentObject var fleet: Fleet
    var body: some View {
        MenuBarContent(m: fleet.current)
    }
}

struct MenuBarContent: View {
    @EnvironmentObject var fleet: Fleet
    @ObservedObject var m: Monitor
    @Environment(\.openWindow) var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "tv").foregroundStyle(Tint.cpu)
                if fleet.monitors.count > 1 {
                    Picker("", selection: Binding(get: { fleet.current.id }, set: { fleet.selectedID = $0 })) {
                        ForEach(fleet.monitors) { TVName(m: $0).tag($0.id) }
                    }.labelsHidden().pickerStyle(.menu).fixedSize()
                } else {
                    Text(m.tv?.name ?? (m.report.model == missing ? "TVScope" : m.report.brandModel)).font(.headline).lineLimit(1)
                }
                Spacer()
                Pill(text: m.online ? "Live" : "Offline", color: m.online ? Tint.good : Tint.bad)
            }
            if m.online {
                HStack(spacing: 14) {
                    mini("CPU", m.values["CPU"], Tint.cpu)
                    mini("RAM", m.values["Memory"], Tint.memory)
                    VStack(alignment: .leading) {
                        Text("Wi-Fi").font(.caption).foregroundStyle(.secondary)
                        Text(m.report.signal).font(.callout.weight(.semibold))
                        Text(fmt(m.values["Download"], " Mbps ↓").dashed).font(.caption).monospacedDigit()
                    }
                }
                TrendChart(history: m.history, keys: [("CPU", Tint.cpu), ("Memory", Tint.memory)], height: 60, domain: 0...100, axis: false)
                if let fg = Optional(m.report.foreground), fg.isPackage { Label(AppInfo.friendlyName(fg), systemImage: "play.rectangle").font(.callout) }
                HStack(spacing: 6) {
                    ForEach([RemoteKey.back, .home, .play, .volumeDown, .volumeUp, .mute], id: \.self) { key in
                        Button { m.press(key) } label: { Image(systemName: key.symbol).frame(width: 30, height: 24) }.buttonStyle(.bordered).help(key.title).accessibilityLabel(key.title)
                    }
                }
            } else {
                Text(m.status).font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Open TVScope") { openWindow(id: "monitor"); NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true) }
                Spacer()
                Button(m.online ? "Standby" : "Wake") {
                    if m.online { m.pending = .power(.standby); openWindow(id: "monitor"); NSApp.activate(ignoringOtherApps: true) } else { Task { await m.wake() } }
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
        }.padding(14).frame(width: 310)
    }
    func mini(_ title: String, _ v: Double?, _ tint: Color) -> some View {
        ZStack {
            Ring(value: v, tint: tint, width: 6)
            VStack(spacing: 0) {
                Text(fmt(v, "%", 0).dashed).font(.callout.bold()).monospacedDigit()
                Text(title).font(.caption2).foregroundStyle(.secondary)
            }
        }.frame(width: 62, height: 62)
    }
}
