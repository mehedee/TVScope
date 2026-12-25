import Foundation
import AppKit

/// Long-term health history for one TV, stored per TV identity in Application Support.
/// Points are aggregated per minute and kept for 8 days; events are kept for 30 days.
@MainActor final class HealthStore: ObservableObject {
    struct Point: Codable, Identifiable {
        var id: Date { time }
        var time: Date
        var cpu: Double?
        var memory: Double?
        var wifi: Double?
        var temperature: Double?
        var storage: Double?
        var online: Bool
    }
    struct Event: Codable, Identifiable, Hashable {
        var id = UUID()
        var time: Date
        var kind: String
        var detail: String
        var symbol: String {
            switch kind {
            case "restart": "arrow.clockwise.circle"
            case "wifi-drop": "wifi.slash"
            case "crash", "anr": "exclamationmark.triangle"
            case "low-storage": "internaldrive"
            case "offline": "bolt.horizontal.circle"
            case "update": "arrow.down.app"
            case "schedule": "calendar.badge.clock"
            default: "hand.tap"
            }
        }
    }
    struct Update: Codable, Identifiable, Hashable {
        var id: String { package + version }
        var package: String
        var version: String
        var previous: String
        var time: Date
    }
    private struct Store: Codable {
        var points = [Point]()
        var events = [Event]()
        var versions = [String: String]()
        var updates = [Update]()
        var lastReport: Date?
    }

    let fingerprint: String
    @Published private(set) var points = [Point]()
    @Published private(set) var events = [Event]()
    @Published private(set) var updates = [Update]()
    private var versions = [String: String]()
    private(set) var lastReport: Date?
    private var bucket = [Sample]()
    private var bucketOnline = true
    private var bucketMinute: Date?
    private var dirty = false
    private var lastSave = Date.distantPast
    private let url: URL?

    static var folder: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return folder(in: base)
    }
    static func folder(in base: URL) -> URL {
        let dir = base.appendingPathComponent("TVScope", isDirectory: true)
        // Carry over history saved before the rename; fails harmlessly when there is none or TVScope already exists.
        try? FileManager.default.moveItem(at: base.appendingPathComponent(OldName.folder, isDirectory: true), to: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    init(fingerprint: String, persist: Bool = true) {
        self.fingerprint = fingerprint
        let safe = fingerprint.filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(48)
        url = persist ? Self.folder?.appendingPathComponent("health-\(safe).json") : nil
        if let url, let data = try? Data(contentsOf: url), let store = try? JSONDecoder.iso.decode(Store.self, from: data) {
            points = store.points; events = store.events; versions = store.versions; updates = store.updates; lastReport = store.lastReport
        }
        prune()
    }

    /// Adds one sample; samples are averaged into one point per minute.
    func record(_ sample: Sample, online: Bool, now: Date = Date()) {
        let minute = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
        if let current = bucketMinute, current != minute { flush() }
        bucketMinute = minute
        if online { bucket.append(sample) } else { bucketOnline = false }
        if now.timeIntervalSince(lastSave) > 120 { save() }
    }

    private func flush() {
        guard let minute = bucketMinute else { return }
        func avg(_ key: String) -> Double? {
            let list = bucket.compactMap { $0.values[key] }
            return list.isEmpty ? nil : list.reduce(0, +) / Double(list.count)
        }
        let point = Point(time: minute, cpu: avg("CPU"), memory: avg("Memory"), wifi: avg("Wi-Fi"), temperature: avg("Temperature"), storage: avg("Storage free"), online: bucketOnline && !bucket.isEmpty)
        points.append(point)
        bucket = []; bucketOnline = true; bucketMinute = nil; dirty = true
        prune()
    }

    func event(_ kind: String, _ detail: String, at time: Date = Date()) {
        // Collapse repeats of the same event within five minutes.
        if let last = events.last, last.kind == kind, last.detail == detail, time.timeIntervalSince(last.time) < 300 { return }
        events.append(Event(time: time, kind: kind, detail: detail))
        dirty = true; save()
    }

    /// Records something found in the TV's log at the time it happened. The log is read again on every launch, so repeats are ignored.
    func logged(_ kind: String, _ detail: String, at time: Date) {
        guard !events.contains(where: { $0.kind == kind && $0.detail == detail && abs($0.time.timeIntervalSince(time)) < 300 }) else { return }
        events.insert(Event(time: time, kind: kind, detail: detail), at: events.firstIndex { $0.time > time } ?? events.endIndex)
        dirty = true; save()
    }

    /// Compares installed versions with the last inventory and records app updates.
    func watchUpdates(_ apps: [AppInfo], now: Date = Date()) {
        let current = Dictionary(apps.filter { !$0.versionCode.isEmpty }.map { ($0.package, $0.versionCode) }, uniquingKeysWith: { a, _ in a })
        guard !current.isEmpty else { return }
        if !versions.isEmpty {
            for (package, version) in current {
                guard let old = versions[package], old != version else { continue }
                updates.append(Update(package: package, version: version, previous: old, time: now))
                event("update", "\(AppInfo.friendlyName(package)) updated", at: now)
            }
            for package in versions.keys where current[package] == nil {
                event("update", "\(AppInfo.friendlyName(package)) removed", at: now)
            }
        }
        versions = current; dirty = true; save()
    }

    func prune(now: Date = Date()) {
        points.removeAll { now.timeIntervalSince($0.time) > 8 * 86400 }
        events.removeAll { now.timeIntervalSince($0.time) > 30 * 86400 }
        updates.removeAll { now.timeIntervalSince($0.time) > 60 * 86400 }
    }

    func save() {
        guard dirty, let url else { return }
        let store = Store(points: points, events: events, versions: versions, updates: updates, lastReport: lastReport)
        if let data = try? JSONEncoder.iso.encode(store) { try? data.write(to: url, options: .atomic) }
        dirty = false; lastSave = Date()
    }

    func markReported(_ date: Date = Date()) { lastReport = date; dirty = true; save() }

    // MARK: Summaries

    func points(since interval: TimeInterval, now: Date = Date()) -> [Point] { points.filter { now.timeIntervalSince($0.time) <= interval } }
    func events(since interval: TimeInterval, now: Date = Date()) -> [Event] { events.filter { now.timeIntervalSince($0.time) <= interval } }
    /// Share of minutes the TV answered, among minutes the Mac was watching.
    func uptime(since interval: TimeInterval, now: Date = Date()) -> Double? {
        let list = points(since: interval, now: now)
        guard !list.isEmpty else { return nil }
        return Double(list.filter(\.online).count) / Double(list.count) * 100
    }

    /// A self-contained HTML report for the last seven days. It contains no addresses or network names.
    func weeklyReport(name: String, model: String, now: Date = Date()) -> String {
        let week = 7 * 86400.0
        let list = points(since: week, now: now), evts = events(since: week, now: now)
        func stat(_ path: KeyPath<Point, Double?>) -> (Double, Double)? {
            let values = list.compactMap { $0[keyPath: path] }
            guard !values.isEmpty else { return nil }
            return (values.reduce(0, +) / Double(values.count), values.max() ?? 0)
        }
        func row(_ label: String, _ s: (Double, Double)?, _ unit: String) -> String {
            guard let s else { return "<tr><td>\(label)</td><td colspan=2>No data</td></tr>" }
            return "<tr><td>\(label)</td><td>\(fmt(s.0, unit, 1))</td><td>\(fmt(s.1, unit, 1))</td></tr>"
        }
        let counts = Dictionary(grouping: evts, by: \.kind).mapValues(\.count)
        let spark = svg(list.compactMap { p in p.cpu.map { (p.time, $0) } }, color: "#4f8cff")
        let mem = svg(list.compactMap { p in p.memory.map { (p.time, $0) } }, color: "#2bd4a4")
        let esc = { (s: String) in s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
        let eventRows = evts.suffix(60).reversed().map { "<tr><td>\($0.time.formatted(date: .abbreviated, time: .shortened))</td><td>\(esc($0.detail))</td></tr>" }.joined()
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8"><title>\(esc(name)) · Weekly health</title>
        <style>body{font:15px -apple-system,system-ui;margin:40px auto;max-width:860px;color:#1d2433;padding:0 20px}h1{margin-bottom:4px}.sub{color:#6b7385}
        .grid{display:grid;grid-template-columns:repeat(4,1fr);gap:12px;margin:24px 0}.tile{background:#f3f6fb;border-radius:14px;padding:14px}.tile b{display:block;font-size:24px}
        table{border-collapse:collapse;width:100%;margin:12px 0 28px}td,th{text-align:left;padding:7px 10px;border-bottom:1px solid #e5e8ef}svg{width:100%;height:90px;background:#f7f9fc;border-radius:12px}
        @media(prefers-color-scheme:dark){body{background:#111522;color:#e6e9f2}.tile,svg{background:#1b2133}td,th{border-color:#2a3146}.sub{color:#98a0b5}}</style></head><body>
        <h1>\(esc(name))</h1><div class="sub">\(esc(model)) · \(now.addingTimeInterval(-week).formatted(date: .abbreviated, time: .omitted)) – \(now.formatted(date: .abbreviated, time: .omitted))</div>
        <div class="grid"><div class="tile"><b>\(uptime(since: week, now: now).map { fmt($0, "%", 1) } ?? "—")</b>Reachable while watched</div>
        <div class="tile"><b>\(counts["restart"] ?? 0)</b>Restarts</div><div class="tile"><b>\((counts["crash"] ?? 0) + (counts["anr"] ?? 0))</b>App crashes &amp; freezes</div>
        <div class="tile"><b>\(counts["wifi-drop"] ?? 0)</b>Wi-Fi drops</div></div>
        <h2>CPU</h2>\(spark)<h2>Memory</h2>\(mem)
        <table><tr><th>Reading</th><th>Average</th><th>Peak</th></tr>\(row("CPU", stat(\.cpu), "%"))\(row("Memory", stat(\.memory), "%"))\(row("Wi-Fi signal", stat(\.wifi), " dBm"))\(row("Temperature", stat(\.temperature), " °C"))</table>
        <h2>Events</h2><table>\(eventRows.isEmpty ? "<tr><td>No events this week.</td></tr>" : eventRows)</table>
        <p class="sub">Generated by TVScope. Readings are only collected while the Mac app is running.</p></body></html>
        """
    }

    private func svg(_ values: [(Date, Double)], color: String) -> String {
        guard values.count > 1, let first = values.first?.0, let last = values.last?.0, last > first else { return "<p class=sub>Not enough data yet.</p>" }
        let span = last.timeIntervalSince(first), top = max(values.map(\.1).max() ?? 100, 1)
        let step = max(1, values.count / 400)
        let pts = stride(from: 0, to: values.count, by: step).map { i -> String in
            let (t, v) = values[i]
            return String(format: "%.1f,%.1f", t.timeIntervalSince(first) / span * 1000, 88 - v / top * 84)
        }.joined(separator: " ")
        return "<svg viewBox=\"0 0 1000 90\" preserveAspectRatio=\"none\"><polyline fill=\"none\" stroke=\"\(color)\" stroke-width=\"2\" points=\"\(pts)\"/></svg>"
    }
}

extension JSONEncoder { static var iso: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e } }
extension JSONDecoder { static var iso: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d } }

extension Monitor {
    /// Writes the weekly report once every seven days (if enabled) and notifies.
    func weeklyReportIfDue() {
        guard UserDefaults.standard.object(forKey: "weeklyReport") as? Bool ?? true, let health, let first = health.points.first else { return }
        let since = health.lastReport ?? first.time
        guard Date().timeIntervalSince(since) >= 7 * 86400 else { return }
        if let url = writeWeeklyReport() {
            health.markReported()
            Notifier.post("report", "Weekly report for \(tv?.name ?? "your TV")", "Saved to \(url.lastPathComponent).")
        }
    }
    @discardableResult func writeWeeklyReport() -> URL? {
        guard let health, let folder = HealthStore.folder?.appendingPathComponent("Reports", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(tv?.name ?? "TV") \(Date().formatted(.iso8601.year().month().day())).html")
        do {
            try health.weeklyReport(name: tv?.name ?? "TV", model: report.brandModel).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch { notice = error.localizedDescription; return nil }
    }
}
