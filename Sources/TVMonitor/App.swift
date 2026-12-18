import SwiftUI
import Charts

@main struct TVApp: App {
    @StateObject private var model = Monitor()
    var body: some Scene {
        Window("TV-Monitor", id: "monitor") {
            Root().environmentObject(model).frame(minWidth: 1040, minHeight: 680)
                .task { await model.list(auto: true) }
        }
        .defaultSize(width: 1280, height: 840)
        .windowToolbarStyle(.unified(showsTitle: false))
        MenuBarExtra {
            MenuBarPanel().environmentObject(model)
        } label: {
            Label(model.online ? "\(Int(model.values["CPU"] ?? 0))%" : "TV", systemImage: model.online ? "tv.fill" : "tv")
        }
        .menuBarExtraStyle(.window)
    }
}

enum Area: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case remote = "Remote", power = "Power"
    case wifi = "Wi-Fi & Network", bluetooth = "Bluetooth & Remotes"
    case cpu = "CPU", memory = "Memory", processes = "Processes", storage = "Storage"
    case apps = "Apps", disabled = "Disabled Apps", freeMemory = "Free Up Memory"
    case settings = "TV Settings", sony = "Sony & Display", system = "System Info", events = "Event Log", metrics = "All Readings"
    case devices = "Devices"
    var id: Self { self }
    var icon: String {
        switch self {
        case .dashboard: "square.grid.2x2.fill"
        case .remote: "av.remote.fill"
        case .power: "power"
        case .wifi: "wifi"
        case .bluetooth: "headphones"
        case .cpu: "cpu.fill"
        case .memory: "memorychip.fill"
        case .processes: "list.bullet.rectangle.fill"
        case .storage: "internaldrive.fill"
        case .apps: "app.badge.fill"
        case .disabled: "nosign.app.fill"
        case .freeMemory: "wand.and.sparkles"
        case .settings: "slider.horizontal.3"
        case .sony: "sparkles.tv.fill"
        case .system: "info.circle.fill"
        case .events: "list.bullet.clipboard.fill"
        case .metrics: "tablecells.fill"
        case .devices: "tv.and.mediabox.fill"
        }
    }
    static let sections: [(String, [Area])] = [
        ("Overview", [.dashboard]),
        ("TV Controls", [.remote, .power, .settings]),
        ("Connectivity", [.wifi, .bluetooth]),
        ("Performance", [.cpu, .memory, .processes, .storage]),
        ("Applications", [.apps, .disabled, .freeMemory]),
        ("Advanced", [.sony, .system, .events, .metrics]),
    ]
}

struct Root: View {
    @EnvironmentObject var m: Monitor
    /// `-startArea "Free Up Memory"` opens a page directly (used for screenshots and support).
    @State var area: Area? = Area(rawValue: UserDefaults.standard.string(forKey: "startArea") ?? "") ?? .dashboard
    @State var configuring = false
    var body: some View {
        NavigationSplitView {
            List(selection: $area) {
                ForEach(Area.sections, id: \.0) { title, items in
                    Section(title) {
                        ForEach(items) { a in
                            Label(a.rawValue, systemImage: a.icon).tag(a)
                                .badge(a == .disabled ? m.report["disabled"].lines.count : 0)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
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
                        case .remote: RemoteView()
                        case .power: PowerView()
                        case .settings: SettingsView()
                        case .wifi: WiFiView()
                        case .bluetooth: BluetoothView()
                        case .cpu: CPUView()
                        case .memory: MemoryView(area: $area)
                        case .processes: Processes()
                        case .storage: StorageView()
                        case .apps: AppsView(disabledOnly: false).id("apps")
                        case .disabled: AppsView(disabledOnly: true).id("disabled")
                        case .freeMemory: FreeMemoryView()
                        case .sony: SonyView()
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
                    if m.online {
                        Button { m.paused.toggle(); m.refresh = true } label: { Label(m.paused ? "Resume" : "Pause", systemImage: m.paused ? "play.fill" : "pause.fill") }
                            .keyboardShortcut("p").help(m.paused ? "Resume live updates" : "Pause live updates")
                        Button { m.refresh = true } label: { Label("Refresh", systemImage: "arrow.clockwise") }.keyboardShortcut("r").help("Refresh now")
                        Button { m.export() } label: { Label("Export CSV", systemImage: "square.and.arrow.up") }.disabled(m.session.isEmpty).help("Export this session as CSV")
                        Button { configuring = true } label: { Label("Preferences", systemImage: "gearshape") }.help("Charts, alerts and control level")
                    }
                }
            }
        }
        .sheet(isPresented: $configuring) { Preferences().environmentObject(m) }
        .confirmationDialog(m.pending?.title ?? "", isPresented: Binding(get: { m.pending != nil }, set: { if !$0 { m.pending = nil } }), titleVisibility: .visible, presenting: m.pending) { change in
            Button(change.destructive ? "Continue" : "Apply", role: change.destructive ? .destructive : nil) { Task { await m.perform(change) } }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            Text(change.warning + "\n\nTV: " + m.report.model + " · verified before running")
        }
        .onChange(of: m.profile) { old, new in if old == nil && new != nil && area == .devices { area = .dashboard } }
    }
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
            Image(systemName: "tv.inset.filled").font(.system(size: 26)).foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(LinearGradient(colors: [Tint.cpu, Tint.memory], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(area == .dashboard ? (m.current?.name ?? "Your TV") : area.rawValue).font(.title.bold())
                HStack(spacing: 8) {
                    Text("Sony BRAVIA " + r.model).foregroundStyle(.secondary)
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

struct DeviceChip: View {
    @EnvironmentObject var m: Monitor
    @Binding var area: Area?
    var body: some View {
        Button { area = .devices } label: {
            HStack(spacing: 10) {
                Circle().fill(m.online ? (m.paused ? Tint.warn : Tint.good) : Tint.bad).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(m.report.model == missing ? "Choose a TV" : m.report.model).font(.callout.weight(.semibold))
                    Text(m.online ? m.status : "Devices & setup").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10)).padding(10)
        }.buttonStyle(.plain)
    }
}

struct MenuBarPanel: View {
    @EnvironmentObject var m: Monitor
    @Environment(\.openWindow) var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "tv.fill").foregroundStyle(Tint.cpu)
                Text(m.report.model == missing ? "TV-Monitor" : m.report.model).font(.headline)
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
            } else {
                Text(m.status).font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Open TV-Monitor") { openWindow(id: "monitor"); NSApp.activate(ignoringOtherApps: true) }
                Spacer()
                Button(m.online ? "Standby" : "Wake") {
                    if m.online { m.pending = .power(.standby); openWindow(id: "monitor"); NSApp.activate(ignoringOtherApps: true) } else { Task { await m.wake() } }
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
        }.padding(14).frame(width: 300)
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
