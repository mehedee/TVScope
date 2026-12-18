import SwiftUI
import Charts

struct Dashboard: View {
    @EnvironmentObject var m: Monitor
    @Binding var area: Area?
    var body: some View {
        let v = m.values, r = m.report
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
                    StatTile(title: "CPU", value: fmt(v["CPU"], "%", 0), caption: "\(r.processor) · \(r.cores.count) cores", symbol: "cpu.fill", tint: Tint.cpu, history: m.history, key: "CPU", domain: 0...100)
                    StatTile(title: "Memory", value: fmt(v["Available MiB"].map { $0 / 1024 }, " GB", 2) + " free", caption: "of " + fmt(v["Total MiB"].map { $0 / 1024 }, " GB", 2) + " usable RAM", symbol: "memorychip.fill", tint: Tint.memory, history: m.history, key: "Available MiB")
                    StatTile(title: "Wi-Fi", value: r.signal, caption: [r.ssid == missing ? nil : r.ssid, r.band == missing ? nil : r.band, fmt(v["Wi-Fi"], " dBm", 0)].compactMap { $0 }.joined(separator: " · "), symbol: "wifi", tint: Tint.network, history: m.history, key: "Wi-Fi")
                    StatTile(title: "Network", value: fmt(v["Download"], " Mbps", 1), caption: "Download now · upload " + fmt(v["Upload"], " Mbps", 1), symbol: "arrow.down.circle.fill", tint: Tint.upload, history: m.history, key: "Download")
                }
                HStack(alignment: .top, spacing: 14) {
                    Health(area: $area).frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "Live activity", subtitle: "last \(m.history.count) samples")
                        TrendChart(history: m.history, keys: [("CPU", Tint.cpu), ("Memory", Tint.memory)], height: 150, domain: 0...100, unit: "%")
                        HStack(spacing: 16) {
                            Label("CPU", systemImage: "circle.fill").foregroundStyle(Tint.cpu)
                            Label("Memory in use", systemImage: "circle.fill").foregroundStyle(Tint.memory)
                        }.font(.caption).labelStyle(DotLabel())
                    }.card().frame(maxWidth: .infinity)
                }
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "Busiest apps right now")
                        ForEach(r.apps.filter(\.running).sorted { ($0.cpu, $0.memoryKiB) > ($1.cpu, $1.memoryKiB) }.prefix(5)) { app in
                            HStack(spacing: 10) {
                                AppTile(name: app.name, package: app.package, size: 28)
                                Text(app.name).lineLimit(1)
                                Spacer()
                                Text(bytes(Double(app.memoryKiB) * 1024)).foregroundStyle(.secondary).monospacedDigit()
                                Text(fmt(app.cpu, "%", 0)).monospacedDigit().frame(width: 44, alignment: .trailing)
                            }
                        }
                        Button("All processes →") { area = .processes }.buttonStyle(.link)
                    }.card().frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "At a glance")
                        Row(label: "Storage", value: fmt(v["Storage free"], " GB", 1) + " free of " + fmt(v["Storage total"], " GB", 1))
                        Row(label: "Bluetooth", value: r.bluetoothState + " · " + fmt(v["Bonded"], " paired", 0))
                        Row(label: "Remote", value: r.remoteSummary)
                        Row(label: "Up for", value: uptime(v["Uptime · h"]))
                        Row(label: "Android", value: r.android + " · " + r.val("id", "ro.build.version.security_patch:"))
                        Row(label: "Free-up suggestion", value: suggestion(r))
                    }.card().frame(maxWidth: .infinity)
                }
            }.padding(.bottom, 20)
        }
    }
    func suggestion(_ r: Report) -> String {
        let n = r.memoryPlan.filter { $0.verdict == .recommended }
        return n.isEmpty ? "Nothing to free" : "\(n.count) idle app\(n.count == 1 ? "" : "s") · " + bytes(Double(n.map(\.kib).reduce(0, +)) * 1024)
    }
}
func uptime(_ hours: Double?) -> String {
    guard let hours else { return missing }
    let d = Int(hours) / 24, h = Int(hours) % 24
    return d > 0 ? "\(d) d \(h) h" : "\(h) h \(Int(hours * 60) % 60) min"
}
struct DotLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon.imageScale(.small); configuration.title.foregroundStyle(.secondary) }
    }
}

/// "Is anything wrong?" — plain-language checks with a link to the page that explains more.
struct Health: View {
    @EnvironmentObject var m: Monitor
    @Binding var area: Area?
    var items: [(String, String, Color, Area)] {
        let v = m.values, r = m.report
        var out = [(String, String, Color, Area)]()
        let mem = v["Memory"] ?? 0
        out.append(mem > 85 ? ("Memory is tight", "\(Int(mem))% in use. Free Up Memory can help.", Tint.warn, .freeMemory) : ("Memory is healthy", fmt(v["Available MiB"], " MiB", 0) + " available", Tint.good, .memory))
        let cpu = v["CPU"] ?? 0
        out.append(cpu > 85 ? ("CPU is busy", "\(Int(cpu))% in use", Tint.warn, .cpu) : ("CPU is relaxed", fmt(v["CPU"], "%", 0) + " in use", Tint.good, .cpu))
        let rssi = v["Wi-Fi"]
        out.append(rssi.map { $0 < -72 } == true ? ("Wi-Fi is weak", fmt(rssi, " dBm", 0) + " · move the router closer or use 5 GHz", Tint.warn, .wifi) : ("Wi-Fi is \(r.signal.lowercased())", r.band + " · " + fmt(v["Link Mbps"], " Mbps link", 0), Tint.good, .wifi))
        let free = v["Storage free"] ?? 99
        out.append(free < 0.8 ? ("Storage almost full", fmt(free, " GB", 1) + " left", Tint.bad, .storage) : ("Storage OK", fmt(free, " GB", 1) + " free", Tint.good, .storage))
        let crashes = r.events.filter { $0.contains("am_crash") || $0.contains("am_anr") }.count
        out.append(crashes > 0 ? ("\(crashes) recent app crash\(crashes == 1 ? "" : "es")", "See the event log", Tint.warn, .events) : ("No recent crashes", "In the last 250 Android events", Tint.good, .events))
        if !m.redisabled.isEmpty { out.append(("Firmware re-disabled an app", m.redisabled.map(AppInfo.friendlyName).joined(separator: ", "), Tint.warn, .disabled)) }
        return out
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "TV health")
            ForEach(items, id: \.0) { title, detail, color, target in
                Button { area = target } label: {
                    HStack(spacing: 10) {
                        Image(systemName: color == Tint.good ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(color).font(.title3)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(title).fontWeight(.medium)
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.card()
    }
}

struct CPUView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let v = m.values, r = m.report
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    ZStack {
                        Ring(value: v["CPU"], tint: Tint.cpu, width: 12)
                        VStack(spacing: 0) {
                            Text(fmt(v["CPU"], "%", 0)).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                            Text("in use").font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(width: 130, height: 130).padding(8)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.processor).font(.title2.bold())
                        Text("\(r.cores.count) × ARM \(r.cpuCore) · up to \(fmt(r.maxClock, " GHz", 1)) · \(r.gpu) graphics").foregroundStyle(.secondary)
                        Row(label: "Current clock", value: fmt(v["Clock MHz"], " MHz", 0))
                        Row(label: "Waiting on storage (I/O wait)", value: fmt(v["I/O wait"], "%", 1))
                        Row(label: "Load average (1 / 5 / 15 min)", value: r["load"].words.prefix(3).joined(separator: " / "), note: "Counts tasks running or waiting. On a 4-core TV, a load above 4 means work is queuing.")
                    }
                }.card()
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "CPU history", subtitle: "% of all cores")
                    TrendChart(history: m.history, keys: [("CPU", Tint.cpu), ("I/O wait", Tint.warn)], height: 170, domain: 0...100, unit: "%")
                }.card()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: max(r.cores.count, 1)), spacing: 14) {
                    ForEach(r.cores, id: \.self) { core in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Core " + core.dropFirst(3)).font(.subheadline.weight(.semibold))
                            Text(fmt(v[core], "%", 0)).font(.title2.bold()).monospacedDigit()
                            TrendChart(history: m.history, keys: [(core, Tint.forName(core))], height: 50, domain: 0...100, axis: false)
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
                HStack(spacing: 14) {
                    StatTile(title: "Usable RAM", value: fmt(total / 1024, " GB", 2), caption: "Installed RAM minus what the video and tuner hardware reserve", symbol: "memorychip.fill", tint: Tint.memory)
                    StatTile(title: "Available", value: fmt(avail, " MB", 0), caption: "Free now plus memory Android can reclaim instantly", symbol: "checkmark.circle.fill", tint: Tint.good)
                    StatTile(title: "In use", value: fmt(v["Used MiB"], " MB", 0), caption: fmt(v["Memory"], "% of usable RAM", 0), symbol: "chart.pie.fill", tint: Tint.level(v["Memory"]))
                    StatTile(title: "Memory paging", value: paging(v), caption: fmt(v["Swap MiB"], " MB", 0) + " compressed swap, " + fmt(v["Swap"], "% used", 0) + " (normal when full)", symbol: "arrow.triangle.2.circlepath", tint: (v["Swap in/s"] ?? 0) + (v["Swap out/s"] ?? 0) > 1500 ? Tint.warn : Tint.network)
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
                        Button("Free Up Memory →") { area = .freeMemory }.buttonStyle(.borderedProminent)
                    }
                    let groups = Dictionary(grouping: r.processes.filter { $0.pss != nil && $0.group != nil }, by: { $0.group! })
                        .map { ($0.key, $0.value.compactMap(\.pss).reduce(0, +)) }.sorted { $0.1 > $1.1 }
                    Chart(groups, id: \.0) { g in
                        BarMark(x: .value("MB", Double(g.1) / 1024), y: .value("Group", MemoryView.explain(g.0)))
                            .foregroundStyle(g.0 == "Cached" ? Tint.good : Tint.memory).cornerRadius(4)
                            .annotation(position: .trailing) { Text(fmt(Double(g.1) / 1024, " MB", 0)).font(.caption).foregroundStyle(.secondary) }
                    }.frame(height: CGFloat(max(groups.count, 1)) * 26)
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
        let used = (total ?? 0) - (free ?? 0)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    StatTile(title: "Free space", value: fmt(free, " GB", 2), caption: "of " + fmt(total, " GB", 1) + " for apps and data", symbol: "internaldrive.fill", tint: Tint.storage)
                    StatTile(title: "Used", value: fmt(used, " GB", 2), caption: fmt(total.map { used / max($0, 0.01) * 100 }, "% full", 0), symbol: "chart.pie.fill", tint: Tint.level(total.map { used / max($0, 0.01) * 100 }, warn: 80, bad: 92))
                    StatTile(title: "App cache", value: bytes(apps.compactMap(\.cacheSize).reduce(0, +)), caption: "Temporary files apps can rebuild", symbol: "trash.fill", tint: Tint.warn)
                }
                HStack {
                    Text("Android updates these sizes periodically, so they can be a few minutes old.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear all app caches…") { m.pending = .trimCaches }.disabled(!m.editable)
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "Largest apps")
                    let top = apps.filter { ($0.appSize ?? 0) + ($0.dataSize ?? 0) > 0 }.sorted { ($0.appSize ?? 0) + ($0.dataSize ?? 0) + ($0.cacheSize ?? 0) > ($1.appSize ?? 0) + ($1.dataSize ?? 0) + ($1.cacheSize ?? 0) }.prefix(12)
                    Chart {
                        ForEach(Array(top)) { a in
                            BarMark(x: .value("Size", (a.appSize ?? 0) / 1e6), y: .value("App", a.name)).foregroundStyle(by: .value("Type", "App"))
                            BarMark(x: .value("Size", (a.dataSize ?? 0) / 1e6), y: .value("App", a.name)).foregroundStyle(by: .value("Type", "Data"))
                            BarMark(x: .value("Size", (a.cacheSize ?? 0) / 1e6), y: .value("App", a.name)).foregroundStyle(by: .value("Type", "Cache"))
                        }
                    }
                    .chartForegroundStyleScale(["App": Tint.cpu, "Data": Tint.memory, "Cache": Tint.warn])
                    .chartXAxisLabel("MB").frame(height: CGFloat(max(top.count, 1)) * 26 + 40)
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
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("", selection: $scope) { ForEach(["Apps", "System", "Kernel", "Waiting", "Installed by you", "All"], id: \.self) { Text($0) } }.pickerStyle(.segmented).frame(maxWidth: 520)
                Spacer()
                TextField("Search name or PID", text: $query).textFieldStyle(.roundedBorder).frame(width: 220)
                Text("\(rows.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            Table(rows, selection: $selected, sortOrder: $sortOrder) {
                TableColumn("Name", value: \.name) { p in
                    HStack(spacing: 8) {
                        if p.row.name.packagePart.isPackage { AppTile(name: p.name, package: p.row.name.packagePart, size: 20) }
                        else { Image(systemName: p.row.kernel ? "gearshape.2" : "terminal").frame(width: 20).foregroundStyle(.secondary) }
                        Text(p.name).lineLimit(1)
                    }
                }.width(min: 200, ideal: 300)
                TableColumn("CPU", value: \.cpu) { Text(fmt($0.row.cpu, "%")).monospacedDigit() }.width(60)
                TableColumn("Memory", value: \.pss) { Text($0.row.pss == nil ? "—" : $0.row.memory).monospacedDigit() }.width(85)
                TableColumn("Android class", value: \.group) { Text($0.group).foregroundStyle(.secondary) }.width(140)
                TableColumn("State") { Text($0.row.stateLabel) }.width(110)
                TableColumn("PID") { Text(String($0.row.id)).monospacedDigit().foregroundStyle(.secondary) }.width(55)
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
                if let plan { Label(plan.reason, systemImage: plan.verdict == .protected ? "lock.fill" : "leaf.fill").font(.callout).foregroundStyle(plan.verdict == .protected ? .secondary : Tint.good) }
                else { Label(row.kernel ? "Kernel thread · managed by Linux" : "System service · managed by Android", systemImage: "lock.fill").font(.callout).foregroundStyle(.secondary) }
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
