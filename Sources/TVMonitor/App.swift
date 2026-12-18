import SwiftUI
import Charts

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Closing the window keeps TV-Monitor in the menu bar, still watching in the background.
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
    var body: some Scene {
        Window("TV-Monitor", id: "monitor") {
            Root().environmentObject(fleet).frame(minWidth: 1060, minHeight: 700)
                .task { await fleet.list(auto: true) }
        }
        .defaultSize(width: 1300, height: 860)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { RemoteCommands(fleet: fleet) }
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
            Label(m.online ? "\(Int(m.values["CPU"] ?? 0))%" : "TV", systemImage: m.online ? "tv.fill" : "tv")
        }
    }
}

/// Menu bar template glyph drawn in code: a flat panel on a small stand with a pulse line.
enum MenuGlyph {
    static let image: NSImage? = {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { rect in
            NSColor.black.setStroke(); NSColor.black.setFill()
            let panel = NSBezierPath(roundedRect: NSRect(x: 1, y: 4, width: 16, height: 11), xRadius: 2, yRadius: 2)
            panel.lineWidth = 1.5; panel.stroke()
            let stand = NSBezierPath(roundedRect: NSRect(x: 6, y: 0.5, width: 6, height: 1.6), xRadius: 0.8, yRadius: 0.8); stand.fill()
            let neck = NSBezierPath(rect: NSRect(x: 8.4, y: 1.5, width: 1.2, height: 2.5)); neck.fill()
            let pulse = NSBezierPath()
            pulse.move(to: NSPoint(x: 3.5, y: 9.5)); pulse.line(to: NSPoint(x: 6.5, y: 9.5)); pulse.line(to: NSPoint(x: 8, y: 12.5))
            pulse.line(to: NSPoint(x: 10, y: 6.5)); pulse.line(to: NSPoint(x: 11.5, y: 9.5)); pulse.line(to: NSPoint(x: 14.5, y: 9.5))
            pulse.lineWidth = 1.3; pulse.lineJoinStyle = .round; pulse.lineCapStyle = .round; pulse.stroke()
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

enum Area: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard", health = "Health Timeline"
    case remote = "Remote", play = "Play on TV", launcher = "Launcher", power = "Power", settings = "TV Settings", schedules = "Schedules"
    case wifi = "Wi-Fi & Network", bluetooth = "Bluetooth & Remotes"
    case cpu = "CPU", memory = "Memory", processes = "Processes", storage = "Storage"
    case apps = "Apps", disabled = "Disabled Apps", updates = "App Updates", freeMemory = "Free Up Memory", tuneUp = "Tune-up"
    case display = "Display & Sound", capture = "Screen Capture", system = "System Info", events = "Event Log", metrics = "All Readings"
    case devices = "Devices"
    var id: Self { self }
    /// BRAVIA TVs get the BRAVIA name; other brands get a neutral title.
    func title(sony: Bool) -> String { self == .display && sony ? "BRAVIA & Display" : rawValue }
    var icon: String {
        switch self {
        case .dashboard: "square.grid.2x2.fill"
        case .health: "waveform.path.ecg.rectangle.fill"
        case .remote: "av.remote.fill"
        case .play: "play.tv.fill"
        case .launcher: "square.grid.3x3.fill"
        case .power: "power"
        case .settings: "slider.horizontal.3"
        case .schedules: "calendar.badge.clock"
        case .wifi: "wifi"
        case .bluetooth: "headphones"
        case .cpu: "cpu.fill"
        case .memory: "memorychip.fill"
        case .processes: "list.bullet.rectangle.fill"
        case .storage: "internaldrive.fill"
        case .apps: "app.badge.fill"
        case .disabled: "nosign.app.fill"
        case .updates: "arrow.down.app.fill"
        case .freeMemory: "wand.and.sparkles"
        case .tuneUp: "gauge.with.needle.fill"
        case .display: "sparkles.tv.fill"
        case .capture: "camera.viewfinder"
        case .system: "info.circle.fill"
        case .events: "list.bullet.clipboard.fill"
        case .metrics: "tablecells.fill"
        case .devices: "tv.and.mediabox.fill"
        }
    }
    static let sections: [(String, [Area])] = [
        ("Overview", [.dashboard, .health]),
        ("TV Controls", [.remote, .play, .launcher, .power, .settings, .schedules]),
        ("Connectivity", [.wifi, .bluetooth]),
        ("Performance", [.cpu, .memory, .processes, .storage]),
        ("Applications", [.apps, .disabled, .updates, .freeMemory, .tuneUp]),
        ("Advanced", [.display, .capture, .system, .events, .metrics]),
    ]
}

/// Window root: tracks visibility for background sampling and shows the selected TV.
struct Root: View {
    @EnvironmentObject var fleet: Fleet
    /// `-startArea "Free Up Memory"` opens a page directly (used for screenshots and support).
    @State var area: Area? = Area(rawValue: UserDefaults.standard.string(forKey: "startArea") ?? "") ?? .dashboard
    @AppStorage("hideDockWhenClosed") var hideDock = false
    var body: some View {
        Shell(area: $area)
            .environmentObject(fleet.current)
            .id(fleet.current.id)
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
    @Binding var area: Area?
    @State var configuring = false
    var body: some View {
        let sony = m.report.isSony
        NavigationSplitView {
            List(selection: $area) {
                ForEach(Area.sections, id: \.0) { title, items in
                    Section(title) {
                        ForEach(items) { a in
                            Label(a.title(sony: sony), systemImage: a.icon).tag(a)
                                .badge(badge(a))
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 222, max: 260)
            .safeAreaInset(edge: .bottom) { DeviceChip(area: $area) }
        } detail: {
            VStack(spacing: 0) {
                if let area, area != .devices, !m.history.isEmpty { Hero(area: area) }
                if !m.notice.isEmpty { Notice() }
                Group {
                    if area == .devices || m.history.isEmpty { Setup() }
                    else {
                        switch area ?? .dashboard {
                        case .dashboard: Dashboard(area: $area)
                        case .health: HealthView()
                        case .remote: RemoteView()
                        case .play: PlayView()
                        case .launcher: LauncherView()
                        case .power: PowerView()
                        case .settings: SettingsView()
                        case .schedules: SchedulesView()
                        case .wifi: WiFiView()
                        case .bluetooth: BluetoothView()
                        case .cpu: CPUView()
                        case .memory: MemoryView(area: $area)
                        case .processes: Processes()
                        case .storage: StorageView()
                        case .apps: AppsView(disabledOnly: false).id("apps")
                        case .disabled: AppsView(disabledOnly: true).id("disabled")
                        case .updates: UpdatesView()
                        case .freeMemory: FreeMemoryView()
                        case .tuneUp: TuneUpView()
                        case .display: DisplayView()
                        case .capture: CaptureView()
                        case .system: SystemView()
                        case .events: EventsView()
                        case .metrics: ReadingsView()
                        case .devices: Setup()
                        }
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .background(Backdrop())
            .toolbar {
                ToolbarItemGroup {
                    if fleet.monitors.count > 1 { TVSwitcher() }
                    if m.online {
                        Button { m.paused.toggle(); m.refresh = true } label: { Label(m.paused ? "Resume" : "Pause", systemImage: m.paused ? "play.fill" : "pause.fill") }
                            .keyboardShortcut("p").help(m.paused ? "Resume live updates" : "Pause live updates")
                        Button { m.refresh = true } label: { Label("Refresh", systemImage: "arrow.clockwise") }.help("Refresh now (⌘R)")
                        Button { m.export() } label: { Label("Export CSV", systemImage: "square.and.arrow.up") }.disabled(m.session.isEmpty).help("Export this session as CSV")
                        Button { configuring = true } label: { Label("Preferences", systemImage: "gearshape") }.help("Name, alerts and control level for this TV")
                    }
                }
            }
        }
        .sheet(isPresented: $configuring) { Preferences().environmentObject(m).environmentObject(fleet) }
        .confirmationDialog(m.pending?.title ?? "", isPresented: Binding(get: { m.pending != nil }, set: { if !$0 { m.pending = nil } }), titleVisibility: .visible, presenting: m.pending) { change in
            Button(change.destructive ? "Continue" : "Apply", role: change.destructive ? .destructive : nil) { Task { await m.perform(change) } }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            Text(change.warning + "\n\nTV: " + (m.tv?.name.appending(" · ") ?? "") + m.report.brandModel + " · verified before running")
        }
        .onChange(of: m.profile) { old, new in if old == nil && new != nil && area == .devices { area = .dashboard } }
    }
}

extension Shell {
    func badge(_ a: Area) -> Int {
        switch a {
        case .disabled: return m.report["disabled"].lines.count
        case .updates:
            let week = Date().addingTimeInterval(-7 * 86400)
            return m.health?.updates.filter { $0.time > week }.count ?? 0
        default: return 0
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

struct Backdrop: View {
    @Environment(\.colorScheme) var scheme
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(colors: [Tint.cpu.opacity(scheme == .dark ? 0.12 : 0.07), .clear, Tint.memory.opacity(scheme == .dark ? 0.10 : 0.05)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }.ignoresSafeArea()
    }
}

struct Notice: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: m.busy ? "hourglass" : "info.circle.fill").foregroundStyle(Tint.cpu)
            Text(m.notice).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss") { m.notice = "" }.buttonStyle(.borderless)
        }
        .padding(12).background(Tint.cpu.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 24).padding(.top, 10)
    }
}

/// The page header: TV identity and the few facts that answer "is my TV OK?".
struct Hero: View {
    @EnvironmentObject var m: Monitor
    let area: Area
    var body: some View {
        let r = m.report
        HStack(alignment: .center, spacing: 16) {
            LivePulse(online: m.online && !m.paused)
            VStack(alignment: .leading, spacing: 4) {
                Text(area == .dashboard ? (m.tv?.name ?? "Your TV") : area.title(sony: r.isSony)).font(.title.bold())
                HStack(spacing: 8) {
                    Text(r.brandModel).foregroundStyle(.secondary)
                    Pill(text: m.paused ? "Paused" : m.online ? "Live" : "Offline", color: m.paused ? Tint.warn : m.online ? Tint.good : Tint.bad)
                    Pill(text: r.power, color: r.power == "Awake" ? Tint.good : .secondary, symbol: "power")
                    if r.foreground.isPackage { Pill(text: AppInfo.friendlyName(r.foreground), color: Tint.cpu, symbol: "play.rectangle.fill") }
                    if m.profile == nil && m.online { Pill(text: "Controls locked", color: Tint.warn, symbol: "lock.fill") }
                }.font(.callout)
            }
            Spacer()
            if !m.alerts.isEmpty { Pill(text: m.alerts.joined(separator: " · "), color: Tint.warn, symbol: "exclamationmark.triangle.fill") }
            Text(r.sample.time, style: .time).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 4)
    }
}

/// The TV badge with a soft live glow, driven by the display's refresh (ProMotion aware).
struct LivePulse: View {
    let online: Bool
    @AppStorage("reduceMotion") var reduceMotionSetting = false
    @Environment(\.accessibilityReduceMotion) var systemReduceMotion
    var body: some View {
        let still = !online || reduceMotionSetting || systemReduceMotion
        TimelineView(.animation(minimumInterval: still ? 3600 : nil, paused: still)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let phase = still ? 0.5 : (sin(t * 2.2) + 1) / 2
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Tint.memory.opacity(online ? 0.25 * phase : 0))
                    .frame(width: 52 + 10 * phase, height: 52 + 10 * phase)
                    .blur(radius: 6)
                Image(systemName: "tv.inset.filled").font(.system(size: 26)).foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(LinearGradient(colors: [Tint.cpu, Tint.memory], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .frame(width: 64, height: 64)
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
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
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
                Image(systemName: "tv.fill").foregroundStyle(Tint.cpu)
                if fleet.monitors.count > 1 {
                    Picker("", selection: Binding(get: { fleet.current.id }, set: { fleet.selectedID = $0 })) {
                        ForEach(fleet.monitors) { TVName(m: $0).tag($0.id) }
                    }.labelsHidden().pickerStyle(.menu).fixedSize()
                } else {
                    Text(m.tv?.name ?? (m.report.model == missing ? "TV-Monitor" : m.report.brandModel)).font(.headline).lineLimit(1)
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
                        Text(fmt(m.values["Download"], " Mbps ↓")).font(.caption).monospacedDigit()
                    }
                }
                TrendChart(history: m.history, keys: [("CPU", Tint.cpu), ("Memory", Tint.memory)], height: 60, domain: 0...100, axis: false)
                if let fg = Optional(m.report.foreground), fg.isPackage { Label(AppInfo.friendlyName(fg), systemImage: "play.rectangle.fill").font(.callout) }
                HStack(spacing: 6) {
                    ForEach([RemoteKey.back, .home, .play, .volumeDown, .volumeUp, .mute], id: \.self) { key in
                        Button { m.press(key) } label: { Image(systemName: key.symbol).frame(width: 30, height: 24) }.buttonStyle(.bordered)
                    }
                }
            } else {
                Text(m.status).font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Open TV-Monitor") { openWindow(id: "monitor"); NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true) }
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
                Text(fmt(v, "%", 0)).font(.callout.bold()).monospacedDigit()
                Text(title).font(.caption2).foregroundStyle(.secondary)
            }
        }.frame(width: 62, height: 62)
    }
}
