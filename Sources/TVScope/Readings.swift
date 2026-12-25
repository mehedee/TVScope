import Foundation

let missing = "Unavailable"
extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var lines: [String] { split(separator: "\n").map { String($0).clean } }
    var words: [String] { split(whereSeparator: \.isWhitespace).map(String.init) }
    func match(_ pattern: String) -> String? {
        guard let range = range(of: pattern, options: .regularExpression) else { return nil }
        return String(self[range])
    }
    var isPackage: Bool { match(#"^[a-zA-Z][\w]*(\.[a-zA-Z][\w]*)+$"#) == self && !isEmpty && canBeConverted(to: .ascii) }
    /// "com.google.android.gms.unstable" → package; "com.foo:remote" → "com.foo".
    var packagePart: String { components(separatedBy: ":").first ?? self }
}
func fmt(_ number: Double?, _ unit: String = "", _ precision: Int = 1) -> String {
    number.map { String(format: "%.*f", precision, $0) + unit } ?? missing
}
func bytes(_ value: Double?) -> String {
    guard let value, value >= 0 else { return "—" }
    return ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
}

struct TaskRow: Identifiable, Equatable {
    let id: Int, uid: Int, rss: Int, nice: String, state: String, name: String
    var cpu: Double?, pss: Int?
    /// Android's own memory class for the process, e.g. "Cached", "Foreground", "Native".
    var group: String?
    var kernel: Bool { name.hasPrefix("[") }
    var memory: String { fmt(pss.map { Double($0) / 1024 }, " MiB") }
    var stateLabel: String {
        switch state.prefix(1) {
        case "R": "Running"
        case "S": "Sleeping"
        case "D": "Waiting on I/O"
        case "T": "Stopped"
        case "Z": "Zombie"
        default: state
        }
    }
}
/// "3:46 PM" today, "Thu 10:07 PM" within a week, otherwise the date.
func when(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
    return abs(date.timeIntervalSinceNow) < 6 * 86400 ? date.formatted(.dateTime.weekday().hour().minute()) : date.formatted(date: .abbreviated, time: .shortened)
}

/// One line of Android's event log.
struct LogEvent: Identifiable, Equatable {
    enum Kind: String, CaseIterable { case crash = "am_crash", freeze = "am_anr", lowMemory = "am_low_memory", stopped = "am_kill", closed = "am_proc_died", started = "am_proc_start" }
    /// The log line itself, which is stable between reads.
    let id: String
    let date: Date
    let kind: Kind
    let package: String
    let reason: String
    var name: String { package.packagePart.isPackage ? AppInfo.friendlyName(package.packagePart) : package }
    var isProblem: Bool { kind == .crash || kind == .freeze }

    init?(_ line: String, date: Date) {
        let w = line.split(separator: " ", maxSplits: 4).map(String.init)
        guard w.count > 2, let kind = Kind(rawValue: w[2]) else { return nil }
        id = line; self.date = date; self.kind = kind
        package = w.count > 3 ? w[3] : ""
        reason = w.count > 4 ? Self.explain(w[4].clean) : ""
    }
    static func explain(_ reason: String) -> String {
        if let seconds = reason.match(#"(?<=^empty for )[0-9]+"#).flatMap(Double.init) { return "Idle for " + (seconds < 3600 ? "\(Int(seconds / 60)) min" : uptime(seconds / 3600)) }
        if reason == "kill background" { return "Idle app freed on request" }
        return reason
    }
    /// Seconds into a leap year for "12-25 15:17:18.083"; only differences between two stamps are used.
    static func stamp(_ line: String) -> Double? {
        let n = line.split(whereSeparator: { "-: ".contains($0) }).prefix(5).compactMap { Double($0) }
        guard n.count == 5, (1...12).contains(n[0]), (1...31).contains(n[1]) else { return nil }
        let days = [0, 31, 60, 91, 121, 152, 182, 213, 244, 274, 305, 335][Int(n[0]) - 1]
        return ((Double(days) + n[1]) * 24 + n[2]) * 3600 + n[3] * 60 + n[4]
    }
}
struct Sample: Identifiable {
    let id = UUID()
    var time = Date()
    var values = [String: Double]()
}

struct Report {
    var fields = [String: String]()
    var processes = [TaskRow]()
    var users = [String: Int]()
    var active = Set<String>()
    var counters = [String: [Double]]()
    var previousTime: Double?
    var sample = Sample()
    var lastDetails: Date?
    var taskTime: Date?
    var inventoryTime: Date?
    /// Derived once per sample, off the main thread, so views never recompute them.
    var apps = [AppInfo]()
    var memoryPlan = [MemoryCandidate]()
    subscript(_ key: String) -> String { fields[key] ?? "" }
    func val(_ key: String, _ prefix: String = "") -> String {
        let value = self[key].lines.first(where: { $0.hasPrefix(prefix) }).map { String($0.dropFirst(prefix.count)).clean } ?? ""
        if self[key].localizedCaseInsensitiveContains("permission denied") { return "Permission denied" }
        return value.isEmpty || value == "null" ? missing : value
    }
    var model: String {
        let sku = val("id", "ro.boot.product.hardware.sku:")
        return sku == missing ? val("id", "ro.product.model:") : sku
    }
    var foreground: String { val("front") }
    var maker: String { val("id", "ro.product.manufacturer:") }
    /// Sony BRAVIA detection drives which BRAVIA-only sections are shown.
    var isSony: Bool {
        maker.localizedCaseInsensitiveContains("sony") || ["KD-", "XR-", "KJ-", "BRAVIA"].contains(where: model.hasPrefix)
    }
    var brandModel: String {
        if fields["id"] == nil { return "Android TV" }
        if isSony { return "Sony BRAVIA " + model }
        let m = maker == missing ? "" : maker.prefix(1).uppercased() + maker.dropFirst() + " "
        return m + model
    }
    var home: String { self["home"].contains("/") ? self["home"].components(separatedBy: "/")[0] : missing }
    var blocked: [String] { self["blocked"].lines }
    /// App starts, stops, crashes and freezes from Android's log, newest first.
    var events = [LogEvent]()
    var nowPlaying: NowPlaying?
    /// Seconds each app was on screen since `screenTimeSince`.
    var screenTime = [String: Double]()
    var screenTimeSince: Date?
    /// How far back the TV's log reaches.
    var eventsSince: Date?

    // MARK: Hardware
    var cpuCore: String {
        ["0xd03": "Cortex-A53", "0xd04": "Cortex-A35", "0xd05": "Cortex-A55", "0xd07": "Cortex-A57",
         "0xd08": "Cortex-A72", "0xd09": "Cortex-A73", "0xd0a": "Cortex-A75", "0xd0b": "Cortex-A76"][self["cpupart"].clean] ?? missing
    }
    var gpu: String {
        let parts = self["gpu"].components(separatedBy: ",").map(\.clean)
        return parts.count > 1 ? parts[1] : missing
    }
    var processor: String {
        let soc = val("id", "ro.soc.model:"), vendor = val("id", "ro.soc.manufacturer:")
        if soc == missing { return chip }
        return vendor == missing ? soc : "\(vendor == "Mediatek" ? "MediaTek" : vendor) \(soc)"
    }
    var maxClock: Double? { Double(self["max"].clean).map { $0 / 1e6 } }
    var android: String { val("id", "ro.build.version.release:") }

    // MARK: Ingest
    mutating func ingest(_ output: String) throws {
        var section = "", parts = [String: [String]]()
        for line in output.lines {
            if line.hasPrefix("@") { section = String(line.dropFirst()); parts[section] = [] }
            else if !section.isEmpty { parts[section, default: []].append(line) }
        }
        guard parts["cpu"]?.first?.hasPrefix("cpu ") == true, parts["ram"]?.first?.hasPrefix("MemTotal:") == true else { throw Failure("Incomplete reading from the TV. Retrying.") }
        for (k, v) in parts { fields[k] = v.joined(separator: "\n") }
        if parts["bt"] != nil { lastDetails = Date() }
        if parts["packages"] != nil { inventoryTime = Date() }
        if parts["events"] != nil { updateEvents() }
        if parts["usage"] != nil { updateScreenTime() }
        updateCounters()
        if parts["ps"] != nil || parts["pss"] != nil { taskTime = Date(); updateProcesses() }
        else { finalize() }
    }

    /// Log times have no year and use the TV's clock, so they are placed by their age against that same clock.
    mutating func updateEvents(now: Date = Date()) {
        let clock = self["eventclock"].lines
        guard let tvNow = clock.first.flatMap({ LogEvent.stamp($0) }) else { events = []; eventsSince = nil; return }
        func date(_ line: String) -> Date? {
            guard let t = LogEvent.stamp(line) else { return nil }
            let age = tvNow - t
            // Later than the TV's clock means last year: the log spans New Year.
            return now.addingTimeInterval(-(age < -86400 ? age + 366 * 86400 : max(age, 0)))
        }
        eventsSince = clock.count > 1 ? date(clock[1]) : nil
        events = self["events"].lines.compactMap { line in date(line).flatMap { LogEvent(line, date: $0) } }.sorted { $0.date > $1.date }
        // Android logs a "died" line right after each stop; it adds nothing to the stop and its reason.
        let stops = Dictionary(grouping: events.filter { $0.kind == .stopped }, by: \.package)
        events.removeAll { e in e.kind == .closed && stops[e.package]?.contains { (0..<5).contains(e.date.timeIntervalSince($0.date)) } == true }
    }

    /// Recomputes derived collections and the memory split. Called after every ingest.
    mutating func finalize() {
        apps = computeApps()
        memoryPlan = computeMemoryPlan()
        let appRows = processes.filter { $0.uid >= 10000 && $0.pss != nil }
        guard !appRows.isEmpty, let used = sample.values["Used MiB"] else { return }
        let cached = Double(appRows.filter { $0.group == "Cached" }.compactMap(\.pss).reduce(0, +)) / 1024
        let active = Double(appRows.filter { $0.group != "Cached" }.compactMap(\.pss).reduce(0, +)) / 1024
        sample.values["Apps MiB"] = active
        sample.values["Cached apps MiB"] = cached
        sample.values["System MiB"] = max(used - active - cached, 0)
    }

    mutating func updateCounters() {
        var v = [String: Double]()
        let now = self["uptime"].words.first.flatMap(Double.init)
        let dt = (now ?? 0) - (previousTime ?? 0)
        if dt <= 0 { counters.removeAll() }
        previousTime = now
        v["Uptime · h"] = now.map { $0 / 3600 }
        for row in self["cpu"].lines {
            let name = row.words[0], curr = row.words.dropFirst().prefix(8).compactMap(Double.init)
            defer { counters[name] = curr }
            guard let old = counters[name], old.count == 8, curr.count == 8 else { continue }
            let delta = zip(curr, old).map(-), total = delta.reduce(0, +)
            guard total > 0, delta.allSatisfy({ $0 >= 0 }) else { continue }
            v[name == "cpu" ? "CPU" : name] = 100 * (total - delta[3] - delta[4]) / total
            if name == "cpu" { v["I/O wait"] = 100 * delta[4] / total }
        }
        for row in self["net"].lines {
            let w = row.words
            guard w.count > 9, let rx = Double(w[1]), let tx = Double(w[9]) else { continue }
            v["Received GiB", default: 0] += rx / 1_073_741_824
            v["Sent GiB", default: 0] += tx / 1_073_741_824
            defer { counters[w[0]] = [rx, tx] }
            guard let old = counters[w[0]], dt > 0, rx >= old[0], tx >= old[1] else { continue }
            v["Download", default: 0] += (rx - old[0]) * 8 / dt / 1e6
            v["Upload", default: 0] += (tx - old[1]) * 8 / dt / 1e6
        }
        func mem(_ key: String) -> Double? { val("ram", key + ":").words.first.flatMap(Double.init).map { $0 / 1024 } }
        v["Available MiB"] = mem("MemAvailable")
        v["Total MiB"] = mem("MemTotal")
        if let total = mem("MemTotal"), let free = mem("MemAvailable") { v["Used MiB"] = total - free }
        v["Cached MiB"] = mem("Cached")
        if let total = mem("MemTotal"), total > 0, let free = mem("MemAvailable") { v["Memory"] = (1 - free / total) * 100 }
        if let swap = mem("SwapTotal"), swap > 0, let free = mem("SwapFree") { v["Swap"] = (1 - free / swap) * 100; v["Swap MiB"] = swap }
        let vm = ["pswpin", "pswpout"].map { k in self["vmstat"].lines.first { $0.hasPrefix(k + " ") }?.words.last.flatMap(Double.init) }
        if let i = vm[0], let o = vm[1] {
            if let old = counters["vmstat"], old.count == 2, dt > 0, i >= old[0], o >= old[1] {
                v["Swap in/s"] = (i - old[0]) / dt; v["Swap out/s"] = (o - old[1]) / dt
            }
            counters["vmstat"] = [i, o]
        }
        v["Load"] = self["load"].words.first.flatMap(Double.init)
        v["Clock MHz"] = Double(self["clock"].clean).map { $0 / 1000 }
        v["Wi-Fi"] = val("wifi", "RSSI:").words.first.flatMap(Double.init)
        v["Link Mbps"] = val("wifi", "Link speed:").match("^[0-9]+").flatMap(Double.init)
        v["Bonded"] = Double(val("bt", "Bonded:"))
        let disk = self["disk"].words
        if disk.count >= 5 {
            v["Storage free"] = Double(disk[3]).map { $0 / 1_048_576 }
            v["Storage total"] = Double(disk[1]).map { $0 / 1_048_576 }
        }
        if val("thermal", "HAL Ready:") == "true", let cpu = self["thermal"].lines.first(where: { $0.contains("mType=0,") }) {
            v["Temperature"] = cpu.match(#"(?<=mValue=)-?[\d.]+"#).flatMap(Double.init)
        }
        sample = Sample(values: v)
    }

    mutating func updateProcesses() {
        users.removeAll(); active.removeAll()
        for row in self["user"].lines {
            let w = row.words
            if w.count == 2, w[0].hasPrefix("package:"), let uid = Int(w[1].dropFirst(4)) { users[String(w[0].dropFirst(8))] = uid }
        }
        var app = ""
        for line in self["media"].lines {
            if line.hasPrefix("package=") { app = String(line.dropFirst(8)) }
            if line == "active=true" { active.insert(app) }
        }
        nowPlaying = NowPlaying.parse(self["media"].lines, foreground: foreground)
        var pss = [Int: Int](), owners = [Int: String](), groups = [Int: String](), cpu = [Int: Double]()
        var heading: String?
        for row in self["pss"].lines {
            let amount = row.words.first.flatMap { Int($0.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "K:", with: "")) }
            if let id = row.match(#"(?<=\(pid )\d+"#).flatMap(Int.init) {
                owners[id] = row.words.dropFirst().first; pss[id] = amount; groups[id] = heading
            } else if row.contains("K: ") {
                heading = row.components(separatedBy: "K: ").last?.clean
            }
        }
        for line in self["top"].lines {
            let w = line.words
            if w.count >= 5, let pid = Int(w[0]) { cpu[pid] = Double(w[1]) }
        }
        processes = self["ps"].lines.compactMap { row in
            let w = row.words
            guard w.count >= 6, let pid = Int(w[0]), let uid = Int(w[1]), let rss = Int(w[2]) else { return nil }
            let same = owners[pid] == w[5]
            return TaskRow(id: pid, uid: uid, rss: rss, nice: w[3], state: w[4], name: w.dropFirst(5).joined(separator: " "),
                           cpu: cpu[pid], pss: same ? pss[pid] : nil, group: same ? groups[pid] : nil)
        }
        finalize()
    }

    // Deny by default. Only a user-installed, inactive main package qualifies.
    func allowed(_ row: TaskRow) -> Bool {
        let name = row.name
        return name.isPackage && row.uid >= 10000 && users[name] == row.uid &&
            processes.contains(where: { $0.id == row.id && $0.name == name && $0.uid == row.uid }) &&
            self["ime"] != name && foreground.isPackage && foreground != name && self["home"].contains("/") &&
            !self["home"].hasPrefix(name + "/") && self["media"].contains("active=") && !active.contains(name) &&
            !Self.corePrefixes.contains(where: name.hasPrefix)
    }
    /// Makers' internal packages: idle ones are "Review", never "Recommended".
    static let corePrefixes = ["android.", "com.android.", "com.sony.", "com.google.", "com.sonymobile.", "com.mediatek.",
        "com.hisense.", "com.hisensehitachi.", "com.jamdeo.", "com.tcl.", "com.tcl.tvos.", "com.haier.", "com.xiaomi.", "com.mitv.",
        "com.philips.", "com.tpvision.", "com.amazon.tv.", "com.amazon.device.", "com.amazon.vizzini.", "com.realtek.", "com.amlogic.",
        "com.nvidia.", "com.droidlogic.", "com.mstar.", "com.skyworth.", "com.sharp.", "com.changhong."]

    // MARK: Grouped readings for the inspector pages
    var metricGroups: [String: [String: String]] {
        var groups = [String: [String: String]]()
        func add(_ group: String, _ name: String, _ value: String) { groups[group, default: [:]][name] = value }
        for (group, keys) in ["System": ["id", "wm", "gpu"], "Bluetooth": ["bt"], "Network": ["wifi"], "Display & sound": ["audio", "gfx", "hdmi", "display"], "Power & sensors": ["power", "thermal", "usb"], "Memory": ["ram"]] {
            for key in keys {
                for line in self[key].lines {
                    if line.hasPrefix("Profile:") { add(group, String(line.dropFirst(8)).clean, "Service present"); continue }
                    let pair = line.split(maxSplits: 1, whereSeparator: { $0 == ":" || $0 == "=" })
                    if pair.count == 2 {
                        var label = String(pair[0]).clean
                        if label == "port_id" { label += " " + String(pair[1].prefix(2)).clean }
                        if label == "Link speed" && groups[group]?[label] != nil { continue }
                        add(group, label, String(pair[1]).clean)
                    } else { add(group, line, "Reported") }
                }
            }
        }
        add("System", "Kernel", val("kernel"))
        add("System", "Processor", processor)
        add("System", "CPU core design", cpuCore)
        add("System", "GPU", gpu)
        add("System", "Maximum clock", fmt(maxClock, " GHz", 2))
        add("System", "Installed packages", String(self["packages"].lines.count))
        add("System", "Disabled packages", String(self["disabled"].lines.count))
        add("System", "Services", String(self["services"].lines.dropFirst().count))
        add("System", "Foreground", foreground)
        add("Power & sensors", "CPU temperature", fmt(sample.values["Temperature"], " °C"))
        for line in self["net"].lines {
            let w = line.words
            guard w.count >= 12 else { continue }
            for (i, k) in [(1, "RX bytes"), (2, "RX packets"), (3, "RX errors"), (4, "RX dropped"), (9, "TX bytes"), (10, "TX packets"), (11, "TX errors"), (12, "TX dropped")] where i < w.count { add("Network", w[0] + " " + k, w[i]) }
        }
        return groups
    }
}
