import SwiftUI

enum Area: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard", health = "Health Timeline"
    case remote = "Remote", play = "Play on TV", launcher = "Launcher", settings = "TV Settings", schedules = "Schedules"
    case wifi = "Wi-Fi & Network", bluetooth = "Bluetooth & Remotes"
    case cpu = "CPU", memory = "Memory", storage = "Storage"
    case apps = "Apps", updates = "App Updates", cleanUp = "Clean Up"
    case display = "Display & Sound", capture = "Screen Capture", system = "System Info", events = "Event Log", metrics = "All Readings"
    case devices = "Devices"
    var id: Self { self }
    /// BRAVIA TVs get the BRAVIA name; other brands get a neutral title.
    func title(sony: Bool) -> String { self == .display && sony ? "BRAVIA & Display" : rawValue }
    /// Short name for the tab, where the place already gives the context.
    func tab(sony: Bool) -> String {
        switch self {
        case .health: "Timeline"
        case .apps: "All Apps"
        case .updates: "Updates"
        case .wifi: "Wi-Fi"
        case .bluetooth: "Bluetooth"
        case .display: sony ? "BRAVIA" : "Display"
        default: rawValue
        }
    }
    /// Pages that were merged into this one. Search and `-startArea` still accept their names.
    var formerNames: [String] {
        switch self {
        case .remote: ["Power"]
        case .apps: ["Disabled Apps"]
        case .cleanUp: ["Free Up Memory", "Tune-up"]
        case .cpu: ["Processes"]
        default: []
        }
    }
    static func named(_ name: String) -> Area? { Area(rawValue: name) ?? allCases.first { $0.formerNames.contains(name) } }
    var place: Place? { Place.allCases.first { $0.areas.contains(self) } }
    var icon: String {
        switch self {
        case .dashboard: "house"
        case .health: "chart.xyaxis.line"
        case .remote: "av.remote"
        case .play: "play.tv"
        case .launcher: "square.grid.3x3"
        case .settings: "slider.horizontal.3"
        case .schedules: "calendar.badge.clock"
        case .wifi: "wifi"
        case .bluetooth: "headphones"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .storage: "internaldrive"
        case .apps: "square.grid.2x2"
        case .updates: "arrow.down.app"
        case .cleanUp: "wand.and.sparkles"
        case .display: "sparkles.tv"
        case .capture: "camera.viewfinder"
        case .system: "info.circle"
        case .events: "list.bullet.clipboard"
        case .metrics: "tablecells"
        case .devices: "tv.and.mediabox"
        }
    }
    /// Pages whose current name, tab name or place contains the query.
    static func matching(_ query: String, sony: Bool) -> [Area] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? allCases : allCases.filter { a in
            ([a.rawValue, a.title(sony: sony), a.tab(sony: sony), a.place?.rawValue ?? ""] + a.formerNames).contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }
}

/// The seven sidebar entries. Each groups the pages for one job.
enum Place: String, CaseIterable, Identifiable {
    case home = "Home", remote = "Remote", watch = "Watch", apps = "Apps", performance = "Performance", tv = "This TV", automation = "Automation"
    var id: Self { self }
    var areas: [Area] {
        switch self {
        case .home: [.dashboard]
        case .remote: [.remote]
        case .watch: [.play, .launcher, .capture]
        case .apps: [.apps, .cleanUp, .updates]
        case .performance: [.health, .cpu, .memory, .storage, .events]
        case .tv: [.display, .wifi, .bluetooth, .system, .metrics]
        case .automation: [.schedules, .settings]
        }
    }
    var icon: String {
        switch self {
        case .home: "house"
        case .remote: "av.remote"
        case .watch: "play.tv"
        case .apps: "square.grid.2x2"
        case .performance: "waveform.path.ecg"
        case .tv: "tv"
        case .automation: "clock.arrow.2.circlepath"
        }
    }
    var shortcut: KeyEquivalent { KeyEquivalent(Character(String(Place.allCases.firstIndex(of: self)! + 1))) }
}

/// Which page is open, and the last tab used in each place.
struct Navigation {
    var area: Area? { didSet { remember() } }
    var finding = false
    private var last = [Place: Area]()
    init(area: Area?) { self.area = area; remember() }
    mutating func open(_ place: Place) { area = last[place] ?? place.areas[0] }
    private mutating func remember() { if let area, let place = area.place { last[place] = area } }
}

struct NavigationKey: FocusedValueKey { typealias Value = Binding<Navigation> }
extension FocusedValues {
    var navigation: Binding<Navigation>? { get { self[NavigationKey.self] } set { self[NavigationKey.self] = newValue } }
}

/// Go menu: places (⌘1 to ⌘7), Find Page (⌘K) and the remote panel (⌥⌘R).
struct NavigationCommands: Commands {
    @FocusedValue(\.navigation) var navigation
    @AppStorage("remotePanel") var remotePanel = true
    var body: some Commands {
        CommandMenu("Go") {
            Group {
                ForEach(Place.allCases) { place in
                    Button(place.rawValue) { navigation?.wrappedValue.open(place) }.keyboardShortcut(place.shortcut)
                }
                Divider()
                Button("Find Page…") { navigation?.wrappedValue.finding = true }.keyboardShortcut("k")
            }.disabled(navigation == nil)
            Divider()
            Button(remotePanel ? "Hide Remote Panel" : "Show Remote Panel") { remotePanel.toggle() }.keyboardShortcut("r", modifiers: [.option, .command])
        }
    }
}

/// Tabs for the pages in the current place.
struct PlaceTabs: View {
    @EnvironmentObject var m: Monitor
    @Binding var area: Area?
    let place: Place
    var body: some View {
        let titles = place.areas.map { a in
            let count = m.badge(a)
            return a.tab(sony: m.report.isSony) + (count > 0 ? "  \(count)" : "")
        }
        Steady(value: [area?.rawValue ?? ""] + titles) {
            Picker("Page", selection: Binding(get: { area ?? .dashboard }, set: { area = $0 })) {
                ForEach(Array(zip(place.areas, titles)), id: \.0) { Text($1).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        }.equatable()
    }
}

extension Monitor {
    /// Count shown on the Updates tab.
    func badge(_ a: Area) -> Int {
        switch a {
        case .updates:
            let week = Date().addingTimeInterval(-7 * 86400)
            return health?.updates.filter { $0.time > week }.count ?? 0
        default: return 0
        }
    }
}

/// ⌘K: type part of a page name, press Return. It opens pages only and never runs an action.
struct PageFinder: View {
    @EnvironmentObject var m: Monitor
    @Binding var nav: Navigation
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool
    var body: some View {
        let results = Area.matching(query, sony: m.report.isSony)
        ZStack(alignment: .top) {
            Color.black.opacity(0.22).ignoresSafeArea().onTapGesture { nav.finding = false }.accessibilityHidden(true)
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a page", text: $query).textFieldStyle(.plain).font(.title3).focused($focused)
                        .onSubmit { if results.indices.contains(index) { open(results[index]) } }
                        .onKeyPress(.downArrow) { index = min(index + 1, max(results.count - 1, 0)); return .handled }
                        .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                }.padding(.horizontal, 12).padding(.top, 12)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element) { i, a in
                                Button { open(a) } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: a.icon).frame(width: 22)
                                        Text(a.title(sony: m.report.isSony))
                                        Spacer()
                                        if let place = a.place { Text(place.rawValue).font(.caption).foregroundStyle(.secondary) }
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 7).contentShape(Rectangle())
                                    .background(i == index ? Color.primary.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                                }.buttonStyle(.plain).id(a).accessibilityAddTraits(i == index ? .isSelected : [])
                            }
                            if results.isEmpty { Text("No page matches").foregroundStyle(.secondary).padding(16) }
                        }.padding(.horizontal, 8).padding(.bottom, 8)
                    }
                    .frame(height: 320)
                    .onChange(of: index) { _, i in if results.indices.contains(i) { proxy.scrollTo(results[i]) } }
                }
            }
            .frame(width: 440)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color(nsColor: .separatorColor)))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
            .padding(.top, 70)
        }
        .onExitCommand { nav.finding = false }
        .onChange(of: query) { _, _ in index = 0 }
        .onAppear { focused = true }
        .accessibilityAddTraits(.isModal)
    }
    private func open(_ a: Area) { nav.area = a; nav.finding = false }
}
