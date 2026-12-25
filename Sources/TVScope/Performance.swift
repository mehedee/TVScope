import SwiftUI
import Charts

struct Dashboard: View {
    @EnvironmentObject var m: Monitor
    @Binding var area: Area?
    var body: some View {
        let v = m.values, r = m.report
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                NowPlayingCard()
                Hero(area: $area)
                EqualHeightRow {
                    StatTile(title: "CPU", value: fmt(v["CPU"], "%", 0), caption: "\(r.processor) · \(r.cores.count) cores", symbol: "cpu", tint: Tint.cpu, history: m.history, key: "CPU", domain: 0...100)
                    StatTile(title: "Memory", value: fmt(v["Available MiB"].map { $0 / 1024 }, " GB", 2) + " free", caption: "of " + fmt(v["Total MiB"].map { $0 / 1024 }, " GB", 2) + " usable RAM", symbol: "memorychip", tint: Tint.memory, history: m.history, key: "Available MiB")
                    StatTile(title: "Wi-Fi", value: r.signal, caption: [r.ssid == missing ? nil : r.ssid, r.band == missing ? nil : r.band, fmt(v["Wi-Fi"], " dBm", 0)].compactMap { $0 }.joined(separator: " · "), symbol: "wifi", tint: Tint.network, history: m.history, key: "Wi-Fi")
                    StatTile(title: "Storage", value: fmt(v["Storage free"], " GB", 1) + " free", caption: "of " + fmt(v["Storage total"], " GB", 1) + " for apps and data", symbol: "internaldrive", tint: Tint.storage)
                }
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "Live activity", subtitle: m.history.first.map { "since " + $0.time.formatted(date: .omitted, time: .shortened) } ?? "")
                    TrendChart(history: m.history, keys: [("CPU", Tint.cpu), ("Memory", Tint.memory)], height: 150, domain: 0...100, unit: "%")
                    HStack(spacing: 16) {
                        Label("CPU", systemImage: "circle.fill").foregroundStyle(Tint.cpu)
                        Label("Memory in use", systemImage: "circle.fill").foregroundStyle(Tint.memory)
                    }.font(.caption).labelStyle(DotLabel())
                }.card()
            }.padding(.bottom, 20)
        }
    }
}
func uptime(_ hours: Double?) -> String {
    guard let hours else { return missing }
    let d = Int(hours) / 24, h = Int(hours) % 24
    return d > 0 ? "\(d) d \(h) h" : "\(h) h \(Int(hours * 60) % 60) min"
}
struct DotLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon.imageScale(.small); configuration.title.foregroundStyle(Color.secondary) }
    }
}

/// One plain-language check. `unknown` means the TV hasn't reported the reading, which is not the same as healthy.
struct HealthCheck: Identifiable {
    enum State { case good, unknown, warn, bad
        var color: Color { switch self { case .good: Tint.good; case .unknown: .secondary; case .warn: Tint.warn; case .bad: Tint.bad } }
        var symbol: String { switch self { case .good: "checkmark.circle.fill"; case .unknown: "questionmark.circle"; case .warn, .bad: "exclamationmark.circle.fill" } }
    }
    let state: State
    let title: String
    let detail: String
    let area: Area
    /// The All Apps list to show when the check opens that page.
    var appFilter: String?
    var id: String { title }

    static func all(_ v: [String: Double], _ r: Report, redisabled: [String]) -> [HealthCheck] {
        func unknown(_ name: String, _ area: Area) -> HealthCheck { .init(state: .unknown, title: "No \(name) reading", detail: "The TV hasn't reported this yet", area: area) }
        var out = [HealthCheck]()
        if let mem = v["Memory"] {
            out.append(mem > 85 ? .init(state: .warn, title: "Memory is tight", detail: "\(Int(mem))% in use. Clean Up can help.", area: .cleanUp)
                       : .init(state: .good, title: "Memory is healthy", detail: fmt(v["Available MiB"], " MB", 0) + " available", area: .memory))
        } else { out.append(unknown("memory", .memory)) }
        if let cpu = v["CPU"] {
            out.append(.init(state: cpu > 85 ? .warn : .good, title: cpu > 85 ? "CPU is busy" : "CPU is relaxed", detail: "\(Int(cpu))% on average", area: .cpu))
        } else { out.append(unknown("CPU", .cpu)) }
        if let rssi = v["Wi-Fi"], rssi < 0, rssi > -127 {
            out.append(rssi < -72 ? .init(state: .warn, title: "Wi-Fi is weak", detail: fmt(rssi, " dBm", 0) + " · move the router closer or use 5 GHz", area: .wifi)
                       : .init(state: .good, title: "Wi-Fi is \(r.signal.lowercased())", detail: r.band + " · " + fmt(v["Link Mbps"], " Mbps link", 0), area: .wifi))
        } else { out.append(.init(state: .unknown, title: "No Wi-Fi reading", detail: "Normal when the TV uses a network cable", area: .wifi)) }
        if let free = v["Storage free"] {
            out.append(.init(state: free < 0.8 ? .bad : .good, title: free < 0.8 ? "Storage almost full" : "Storage OK", detail: fmt(free, " GB", 1) + (free < 0.8 ? " left" : " free"), area: .storage))
        } else { out.append(unknown("storage", .storage)) }
        let day = Date().addingTimeInterval(-86400), since = max(r.eventsSince ?? day, day)
        let problems = r.events.filter { $0.isProblem && $0.date >= day }, crashes = problems.count
        if r.fields["events"] == nil { out.append(.init(state: .unknown, title: "No event log yet", detail: "The TV hasn't reported recent crashes", area: .events)) }
        else {
            out.append(crashes > 0 ? .init(state: .warn, title: "\(crashes) recent app crash\(crashes == 1 ? "" : "es")", detail: "Latest: \(problems[0].name), \(when(problems[0].date))", area: .events)
                       : .init(state: .good, title: "No recent crashes", detail: "Checked back to " + when(since), area: .events))
        }
        if !redisabled.isEmpty { out.append(.init(state: .warn, title: "Firmware re-disabled an app", detail: redisabled.map(AppInfo.friendlyName).joined(separator: ", "), area: .apps, appFilter: "Disabled")) }
        return out
    }
    static func summary(_ checks: [HealthCheck], online: Bool) -> (state: State, title: String) {
        guard online else { return (.unknown, "Your TV is offline") }
        let problems = checks.filter { $0.state == .warn || $0.state == .bad }
        if problems.count == 1 { return (problems[0].state, problems[0].title) }
        if !problems.isEmpty { return (problems.contains { $0.state == .bad } ? .bad : .warn, "\(problems.count) things need attention") }
        return checks.contains { $0.state == .good } ? (.good, "Your TV is running well") : (.unknown, "Waiting for the first readings")
    }
}
extension Monitor {
    var healthChecks: [HealthCheck] {
        var v = values
        v["CPU"] = recentCPU
        return HealthCheck.all(v, report, redisabled: redisabled)
    }
}

struct CPUView: View {
    @EnvironmentObject var m: Monitor
    @State private var listing = false
    var body: some View {
        if listing {
            VStack(alignment: .leading, spacing: 12) {
                Button { listing = false } label: { Label("CPU overview", systemImage: "chevron.left") }.buttonStyle(.link)
                Processes()
            }
        } else { overview }
    }
    private var overview: some View {
        let v = m.values, r = m.report
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    ZStack {
                        Ring(value: v["CPU"], tint: Tint.cpu, width: 12)
                        VStack(spacing: 0) {
                            Text(fmt(v["CPU"], "%", 0).dashed).font(.system(size: 30, weight: .semibold)).monospacedDigit()
                            Text("in use").font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(width: 130, height: 130).padding(8)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.processor == missing ? "Processor" : r.processor).font(.title2.weight(.semibold))
                        Text("\(r.cores.count) × ARM \(r.cpuCore) · up to \(fmt(r.maxClock, " GHz", 1)) · \(r.gpu) graphics".dashed).foregroundStyle(.secondary)
                        Row(label: "Current clock", value: fmt(v["Clock MHz"], " MHz", 0))
                        Row(label: "Waiting on storage (I/O wait)", value: fmt(v["I/O wait"], "%", 1))
                        Row(label: "Load average (1 / 5 / 15 min)", value: r["load"].words.prefix(3).joined(separator: " / "), note: "Counts tasks running or waiting. \(r.blocked.count) hardware threads are waiting now and are included, so a high number is normal on this TV.")
                    }
                }.card()
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "CPU history", subtitle: "% of all cores")
                    TrendChart(history: m.history, keys: [("CPU", Tint.cpu), ("I/O wait", Tint.warn)], height: 170, domain: 0...100, unit: "%")
                }.card()
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionTitle(title: "Busiest apps right now")
                        Button("All processes →") { listing = true }.buttonStyle(.link)
                    }
                    ForEach(r.apps.filter(\.running).sorted { ($0.cpu, $0.memoryKiB) > ($1.cpu, $1.memoryKiB) }.prefix(8)) { app in
                        HStack(spacing: 10) {
                            AppTile(name: app.name, package: app.package, size: 28)
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Text(bytes(Double(app.memoryKiB) * 1024)).foregroundStyle(.secondary).monospacedDigit()
                            Text(fmt(app.cpu, "%", 0).dashed).monospacedDigit().frame(width: 44, alignment: .trailing)
                        }
                    }
                }.card()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: min(max(r.cores.count, 1), 4)), spacing: 14) {
                    ForEach(r.cores, id: \.self) { core in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Core " + core.dropFirst(3)).font(.subheadline.weight(.semibold))
                            Text(fmt(v[core], "%", 0).dashed).font(.title2.weight(.semibold)).monospacedDigit()
                            Sparkline(history: m.history, key: core, color: Tint.cpu, domain: 0...100).frame(height: 50)
                        }.card(14)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: "Threads waiting on hardware", subtitle: "\(r.blocked.count)")
                    Text("These threads are blocked in drivers (tuner, video decoder, storage). They raise the load average without using CPU, which is normal on TV chips.").font(.callout).foregroundStyle(.secondary)
                    DisclosureGroup("Show thread names") {
                        Text(Array(Set(r.blocked)).sorted().joined(separator: " · ")).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }.card()
            }.padding(.bottom, 20)
        }
    }
}

struct MemoryView: View {
    @EnvironmentObject var m: Monitor
    @Binding var area: Area?
    var body: some View {
        let v = m.values, r = m.report
        let total = v["Total MiB"] ?? 0, avail = v["Available MiB"] ?? 0
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EqualHeightRow {
                    StatTile(title: "Usable RAM", value: fmt(v["Total MiB"].map { $0 / 1024 }, " GB", 2), caption: "Installed RAM minus what the video and tuner hardware reserve", symbol: "memorychip")
                    StatTile(title: "Available", value: fmt(v["Available MiB"], " MB", 0), caption: "Free now plus memory Android can reclaim instantly", symbol: "checkmark.circle.fill")
                    StatTile(title: "In use", value: fmt(v["Used MiB"], " MB", 0), caption: fmt(v["Memory"], "% of usable RAM", 0), symbol: "chart.pie", tint: Tint.level(v["Memory"]))
                    StatTile(title: "Memory paging", value: paging(v), caption: fmt(v["Swap MiB"], " MB", 0) + " compressed swap, " + fmt(v["Swap"], "% used", 0) + " (normal when full)", symbol: "arrow.triangle.2.circlepath", tint: (v["Swap in/s"] ?? 0) + (v["Swap out/s"] ?? 0) > 1500 ? Tint.warn : .secondary)
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "Available memory", subtitle: "MB")
                    TrendChart(history: m.history, keys: [("Available MiB", Tint.memory)], height: 170, unit: "")
                    let parts = memoryParts(v, total: total, avail: avail)
                    GeometryReader { g in
                        HStack(spacing: 2) {
                            ForEach(parts, id: \.0) { p in RoundedRectangle(cornerRadius: 5).fill(p.2).frame(width: max(g.size.width * p.1 / max(total, 1) - 2, 0)) }
                        }
                    }.frame(height: 12)
                    HStack {
                        ForEach(parts, id: \.0) { p in Label(p.0 + " " + fmt(p.1, " MB", 0), systemImage: "circle.fill").foregroundStyle(p.2) }
                    }.font(.caption).labelStyle(DotLabel())
                }.card()
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionTitle(title: "Memory by Android category")
                        Button("Clean Up →") { area = .cleanUp }.buttonStyle(.borderedProminent)
                    }
                    let groups = Dictionary(grouping: r.processes.filter { $0.pss != nil && $0.group != nil }, by: { $0.group! })
                        .map { ($0.key, $0.value.compactMap(\.pss).reduce(0, +)) }.sorted { $0.1 > $1.1 }
                    BarRows(rows: groups.map { g in (MemoryView.explain(g.0), [(Double(g.1) / 1024, g.0 == "Cached" ? Tint.good : Tint.memory)]) }, unit: " MB")
                    Text("Cached apps are idle and are the first memory Android reclaims, so they are safe to free.").font(.caption).foregroundStyle(.secondary)
                }.card()
            }.padding(.bottom, 20)
        }
    }
    /// Splits RAM into apps in use, idle (reclaimable) apps, Android & hardware, and free.
    func memoryParts(_ v: [String: Double], total: Double, avail: Double) -> [(String, Double, Color)] {
        guard let apps = v["Apps MiB"] else { return [("In use", total - avail, Tint.memory), ("Available", avail, Tint.good.opacity(0.6))] }
        let cached = v["Cached apps MiB"] ?? 0, system = v["System MiB"] ?? 0
        let free = max(total - apps - cached - system, 0)
        return [("Apps in use", apps, Tint.memory), ("Idle apps (reclaimable)", cached, Tint.good.opacity(0.75)),
                ("Android & hardware", system, Tint.cpu), ("Free", free, Color.gray)]
    }
    func paging(_ v: [String: Double]) -> String {
        guard let i = v["Swap in/s"], let o = v["Swap out/s"] else { return "Measuring…" }
        let total = i + o
        return total < 50 ? "Calm" : total < 1500 ? "Light · \(Int(total))/s" : "Heavy · \(Int(total))/s"
    }
    static func explain(_ g: String) -> String {
        ["Native": "System services", "System": "Android core", "Persistent": "Always-on apps", "Persistent Service": "Always-on services",
         "Foreground": "On screen", "Visible": "Visible", "Perceptible": "Noticeable background", "Home": "Home screen", "Previous": "Previous app",
         "B Services": "Older background services", "A Services": "Background services", "Cached": "Idle (cached)", "Heavy Weight": "Heavy apps",
         "Backup": "Backup", "Perceptible Low": "Low-priority background"][g] ?? g
    }
}

struct StorageView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let v = m.values, apps = m.report.apps
        let free = v["Storage free"], total = v["Storage total"]
        let used = total.flatMap { t in free.map { t - $0 } }
        let full = total.flatMap { t in used.map { $0 / max(t, 0.01) * 100 } }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EqualHeightRow {
                    StatTile(title: "Free space", value: fmt(free, " GB", 2), caption: "of " + fmt(total, " GB", 1) + " for apps and data", symbol: "internaldrive")
                    StatTile(title: "Used", value: fmt(used, " GB", 2), caption: fmt(full, "% full", 0), symbol: "chart.pie", tint: Tint.level(full, warn: 80, bad: 92))
                    StatTile(title: "App cache", value: bytes(apps.compactMap(\.cacheSize).reduce(0, +)), caption: "Temporary files apps can rebuild", symbol: "trash")
                }
                HStack {
                    Text("Android updates these sizes periodically, so they can be a few minutes old.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear all app caches…") { m.pending = .trimCaches }.disabled(!m.editable)
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "Largest apps")
                    let top = apps.filter { ($0.appSize ?? 0) + ($0.dataSize ?? 0) > 0 }.sorted { ($0.appSize ?? 0) + ($0.dataSize ?? 0) + ($0.cacheSize ?? 0) > ($1.appSize ?? 0) + ($1.dataSize ?? 0) + ($1.cacheSize ?? 0) }.prefix(12)
                    BarRows(rows: top.map { a in (a.name, [((a.appSize ?? 0) / 1e6, Tint.cpu), ((a.dataSize ?? 0) / 1e6, Tint.memory), ((a.cacheSize ?? 0) / 1e6, Tint.warn)]) }, unit: " MB")
                    HStack(spacing: 16) {
                        Label("App", systemImage: "circle.fill").foregroundStyle(Tint.cpu)
                        Label("Data", systemImage: "circle.fill").foregroundStyle(Tint.memory)
                        Label("Cache", systemImage: "circle.fill").foregroundStyle(Tint.warn)
                    }.font(.caption).labelStyle(DotLabel())
                }.card()
            }.padding(.bottom, 20)
        }
    }
}

struct Processes: View {
    @EnvironmentObject var m: Monitor
    @State var query = ""
    @State var scope = "Apps"
    @State var sortOrder = [KeyPathComparator(\ProcessItem.cpu, order: .reverse)]
    @State var selected: Int?
    struct ProcessItem: Identifiable {
        let row: TaskRow
        var id: Int { row.id }
        var name: String { row.name.packagePart.isPackage ? AppInfo.friendlyName(row.name.packagePart) : row.name }
        var cpu: Double { row.cpu ?? -1 }
        var pss: Int { row.pss ?? -1 }
        var group: String { row.group.map(MemoryView.explain) ?? "—" }
    }
    var rows: [ProcessItem] {
        m.report.processes.filter { p in
            guard query.isEmpty || p.name.localizedCaseInsensitiveContains(query) || String(p.id).contains(query) || AppInfo.friendlyName(p.name.packagePart).localizedCaseInsensitiveContains(query) else { return false }
            switch scope {
            case "Apps": return p.uid >= 10000 && !p.kernel
            case "System": return p.uid < 10000 && !p.kernel
            case "Kernel": return p.kernel
            case "Waiting": return p.state.hasPrefix("D")
            case "Installed by you": return m.report.users[p.name] != nil
            default: return true
            }
        }.map(ProcessItem.init).sorted(using: sortOrder)
    }
    var body: some View {
        let rows = rows
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Show", selection: $scope) { ForEach(["Apps", "System", "Kernel", "Waiting", "Installed by you", "All"], id: \.self) { Text($0) } }.fixedSize()
                Spacer()
                TextField("Search name or PID", text: $query).textFieldStyle(.roundedBorder).frame(minWidth: 120, maxWidth: 220)
                Text("\(rows.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            Later {
                Table(rows, selection: $selected, sortOrder: $sortOrder) {
                    TableColumn("Name", value: \.name) { p in
                        HStack(spacing: 8) {
                            if p.row.name.packagePart.isPackage { AppTile(name: p.name, package: p.row.name.packagePart, size: 20) }
                            else { Image(systemName: p.row.kernel ? "gearshape.2" : "terminal").frame(width: 20).foregroundStyle(.secondary) }
                            Text(p.name).lineLimit(1)
                        }
                    }.width(min: 200, ideal: 300)
                    TableColumn("CPU", value: \.cpu) { Text(fmt($0.row.cpu, "%").dashed).monospacedDigit() }.width(60)
                    TableColumn("Memory", value: \.pss) { Text($0.row.pss == nil ? "—" : $0.row.memory).monospacedDigit() }.width(85)
                    TableColumn("Android class", value: \.group) { Text($0.group).foregroundStyle(.secondary) }.width(140)
                    TableColumn("State") { Text($0.row.stateLabel) }.width(110)
                    TableColumn("PID") { Text(String($0.row.id)).monospacedDigit().foregroundStyle(.secondary) }.width(55)
                }
            }
            .overlay { if rows.isEmpty { Empty(title: "No matching processes", symbol: "magnifyingglass") } }
            if let row = m.report.processes.first(where: { $0.id == selected }) { ProcessDetail(row: row) }
        }
    }
}

struct ProcessDetail: View {
    @EnvironmentObject var m: Monitor
    @AppStorage("controlLevel") var level = ControlLevel.standard.rawValue
    let row: TaskRow
    var body: some View {
        let package = row.name.packagePart
        let plan = m.report.memoryPlan.first { $0.package == package }
        let app = m.report.apps.first { $0.package == package }
        HStack(alignment: .top, spacing: 14) {
            if package.isPackage { AppTile(name: AppInfo.friendlyName(package), package: package, size: 40) }
            VStack(alignment: .leading, spacing: 4) {
                Text(package.isPackage ? AppInfo.friendlyName(package) : row.name).font(.headline)
                Text(row.name + " · PID \(row.id) · UID \(row.uid) · priority \(row.nice)").font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                if let plan { Label(plan.reason, systemImage: plan.verdict == .protected ? "lock" : "leaf").font(.callout).foregroundStyle(plan.verdict == .protected ? .secondary : Tint.good) }
                else { Label(row.kernel ? "Kernel thread · managed by Linux" : "System service · managed by Android", systemImage: "lock").font(.callout).foregroundStyle(.secondary) }
            }
            Spacer()
            if let app, package.isPackage {
                let allowed = canStop(app, plan: plan)
                VStack(alignment: .trailing, spacing: 6) {
                    HStack {
                        if let plan, plan.verdict != .protected { Button("Free memory") { m.pending = .freeMemory([plan]) } }
                        Button("Force stop…", role: .destructive) { m.pending = .app(.forceStop, app) }.disabled(!allowed)
                    }.disabled(!m.editable)
                    if !allowed { Text(hardProtected.contains(package) ? "Protected core component" : "Switch to Advanced in Preferences to stop system apps").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }.card(14)
    }
    func canStop(_ app: AppInfo, plan: MemoryCandidate?) -> Bool {
        guard !hardProtected.contains(app.package), app.package != m.report.home, app.package != m.report["ime"].clean else { return false }
        return !app.system || (ControlLevel(rawValue: level) ?? .standard) != .standard
    }
}
