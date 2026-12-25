import SwiftUI

struct KnownTV: Codable, Identifiable, Equatable {
    var id: String { fingerprint }
    let fingerprint: String
    var model: String
    var address: String
    var wake: String?
    var name: String
    var lastSeen: Date
}

enum ControlLevel: String, CaseIterable, Identifiable {
    case standard = "Standard", advanced = "Advanced", expert = "Expert"
    var id: String { rawValue }
    var detail: String {
        switch self {
        case .standard: "Manage apps you installed. System apps are read-only."
        case .advanced: "Also stop and clear system and vendor apps, and free memory from idle system components."
        case .expert: "Also disable and clear data of system apps. Core Android, the launcher and the keyboard stay protected."
        }
    }
}

/// One connected TV: its sampling loop, readings, history and actions.
@MainActor final class Monitor: ObservableObject, Identifiable {
    /// ADB serial, e.g. "192.168.1.20:5555".
    let id: String
    weak var fleet: Fleet?
    @Published var report = Report()
    @Published var history = [Sample]()
    @Published var status = "Not connected"
    @Published var busy = false
    @Published var paused = false
    @Published var online = false
    @Published var notice = ""
    /// The list shown on All Apps. Kept here so Home can open the disabled apps directly.
    @Published var appFilter = "Installed"
    @Published var pending: Change?
    @Published var changes = [String]()
    @Published var refresh = true
    @Published var reloadApps = false
    @Published var session = [String]()
    @Published var alerts = [String]()
    @Published var profile: String?
    @Published var identityBySerial = true
    @Published var tv: KnownTV?
    @Published var redisabled = [String]()
    @Published var appDetail = [String: String]()
    /// Background: window closed or another TV selected. Samples slowly with light readings only.
    @Published var background = false
    @AppStorage("controlLevel") var levelRaw = ControlLevel.standard.rawValue
    private(set) var bridge: Bridge?
    private var loop: Task<Void, Never>?
    private var generation = UUID()
    private(set) var connectedAddress: String?
    private(set) var health: HealthStore?
    lazy var remote = RemoteRouter(monitor: self)
    lazy var media = MediaController(monitor: self)
    // Event detection state
    private var lastUptime: Double?
    private var wifiUp: Bool?
    private var seenEvents = Set<String>()
    private var eventsRead = false
    private var lowStorageNotified = false

    init(id: String, fleet: Fleet? = nil) { self.id = id; self.fleet = fleet }

    var level: ControlLevel { ControlLevel(rawValue: levelRaw) ?? .standard }
    var actions: Actions? { profile.map { Actions(defaults: .standard, device: $0) } }
    var editable: Bool { online && !busy && !paused && profile != nil }
    var values: [String: Double] { report.sample.values }
    var host: String? { (tv?.address ?? connectedAddress).flatMap { Bridge.endpoint($0) }?.components(separatedBy: ":").first }
    var interval: Int { background ? 60 : (fleet?.interval ?? 3) }

    func end() {
        generation = UUID(); loop?.cancel(); loop = nil; bridge = nil; online = false; paused = false
        Task { await remote.close() }
        media.stopServer()
        session.removeAll()
        status = "Monitoring stopped"
    }

    func start(_ line: String) {
        guard let transport = line.match(#"(?<=transport_id:)[0-9]+"#) else { return }
        loop?.cancel(); generation = UUID()
        let token = generation, adb = Bridge(target: transport)
        bridge = adb; status = "Reading TV…"; connectedAddress = line.words.first
        remote.attach(transport: transport)
        loop = Task {
            var detail = Date.distantPast, tasks = Date.distantPast, failures = 0
            if let (fp, serial) = try? await adb.identify(), token == generation {
                profile = fp; identityBySerial = serial
                tv = fleet?.known.first { $0.fingerprint == fp }
                health = HealthStore(fingerprint: fp)
            }
            while !Task.isCancelled {
                if paused || busy { try? await Task.sleep(for: .milliseconds(400)); continue }
                let full = refresh || Date().timeIntervalSince(detail) > (background ? 300 : 15)
                let jobs = full || Date().timeIntervalSince(tasks) > (background ? 300 : 5)
                let inventory = report.inventoryTime == nil || reloadApps || (background && Date().timeIntervalSince(report.inventoryTime ?? .distantPast) > 3600)
                refresh = false; reloadApps = false
                var scripts = [Bridge.fast]
                if jobs { scripts.append(Bridge.tasks) }
                if full { scripts.append(Bridge.detail) }
                if report.fields["id"] == nil { scripts.append(Bridge.identity) }
                if inventory { scripts.append(Bridge.inventory) }
                do {
                    let output = try await adb.shell(scripts.joined(separator: "\n"))
                    guard token == generation else { return }
                    if busy || paused { refresh = true; continue }
                    // Parsing and derived data run off the main actor; the UI receives one finished snapshot.
                    let base = report
                    let next = try await Task.detached(priority: .userInitiated) { var n = base; try n.ingest(output); return n }.value
                    guard token == generation else { return }
                    if full { detail = Date() }
                    if jobs { tasks = Date() }
                    let wasOnline = online
                    report = next
                    history.append(next.sample)
                    if history.count > 240 { history.removeFirst(history.count - 240) }
                    if session.count < 3600 { session.append(csvLine(next.sample)) }
                    if inventory { checkRedisabled(); health?.watchUpdates(next.apps) }
                    online = true; failures = 0; status = background ? "Live · background" : "Live"
                    remember()
                    checkAlerts()
                    observe(next, reconnected: !wasOnline)
                    health?.record(next.sample, online: true)
                } catch {
                    guard token == generation else { return }
                    if online { health?.event("offline", "Lost connection to the TV") }
                    online = false; failures += 1; refresh = true
                    status = "Reconnecting · " + error.localizedDescription
                    health?.record(Sample(), online: false)
                    if failures >= 3 {
                        status = report.val("power", "mWakefulness=") == "Asleep" ? "TV in standby · Wake it from Remote" : "Offline · reconnecting"
                        if let address = connectedAddress { _ = try? await Bridge.run(["connect", address], timeout: 6) }
                        if failures >= 40 { status = "Offline · reconnect from Devices"; return }
                        try? await Task.sleep(for: .seconds(5))
                        continue
                    }
                }
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    /// Turns readings into health events and notifications.
    private func observe(_ r: Report, reconnected: Bool) {
        let v = r.sample.values
        if let up = v["Uptime · h"] {
            if let last = lastUptime, up + 0.01 < last { health?.event("restart", "The TV restarted"); Notifier.post("restart", "\(tv?.name ?? "TV") restarted", "Android started again \(Int(up * 60)) min ago.") }
            lastUptime = up
        }
        let connected = r.wifiState == "Connected"
        if r.fields["wifi"] != nil, r.val("wifi", "RSSI:") != missing || !connected {
            if let was = wifiUp, was, !connected {
                health?.event("wifi-drop", "Wi-Fi disconnected")
                Notifier.post("wifi", "\(tv?.name ?? "TV") lost Wi-Fi", "The TV disconnected from its network.")
            }
            wifiUp = connected
        }
        for e in r.events.reversed() where e.isProblem && seenEvents.insert(e.id).inserted {
            let what = "\(e.name.isEmpty ? "An app" : e.name) \(e.kind == .crash ? "crashed" : "stopped responding")"
            health?.logged(e.kind == .crash ? "crash" : "anr", what, at: e.date)
            // Problems from before TVScope connected go on the timeline without a notification.
            if eventsRead { Notifier.post("crash", "\(what) on \(tv?.name ?? "the TV")", "See Event Log in TVScope.") }
        }
        if r.fields["events"] != nil { eventsRead = true }
        let limit = UserDefaults.standard.object(forKey: "notifyStorageGB") as? Double ?? 0.5
        if let free = v["Storage free"] {
            if free < limit, !lowStorageNotified {
                lowStorageNotified = true
                health?.event("low-storage", "Storage below \(fmt(limit, " GB", 1))")
                Notifier.post("storage", "\(tv?.name ?? "TV") is low on storage", "\(fmt(free, " GB", 2)) free. Try Tune-up or clear app caches.")
            } else if free > limit * 1.2 { lowStorageNotified = false }
        }
    }

    private func remember() {
        guard let profile, let address = connectedAddress, Bridge.endpoint(address) != nil, let fleet else { return }
        let wake = report.val("wake").lowercased()
        var known = fleet.known.first { $0.fingerprint == profile } ?? KnownTV(fingerprint: profile, model: report.model, address: address, wake: nil, name: fleet.known.isEmpty ? "Living Room TV" : report.brandModel, lastSeen: Date())
        let validWake = Wake.packet(wake) != nil ? wake : known.wake
        guard known.address != address || known.wake != validWake || known.model != report.model || Date().timeIntervalSince(known.lastSeen) > 300 || tv == nil else { return }
        known.address = address; known.wake = validWake; known.model = report.model; known.lastSeen = Date()
        fleet.known.removeAll { $0.fingerprint == profile }; fleet.known.insert(known, at: 0); fleet.saveKnown()
        tv = known
    }

    private func checkRedisabled() {
        guard let actions else { return }
        let disabled = Set(report["disabled"].lines.map { $0.replacingOccurrences(of: "package:", with: "") })
        redisabled = disabled.filter { actions.appNote($0) == "enabled-by-user" }.sorted()
        if !redisabled.isEmpty { notice = "Firmware disabled \(redisabled.map(AppInfo.friendlyName).joined(separator: ", ")) again after you enabled it." }
    }

    /// CPU averaged over the last ten samples (about 30 s), so one short spike doesn't raise a warning.
    var recentCPU: Double? {
        let list = history.suffix(10).compactMap { $0.values["CPU"] }
        return list.isEmpty ? nil : list.reduce(0, +) / Double(list.count)
    }

    func checkAlerts() {
        let defaults = UserDefaults.standard
        var out = [String]()
        for (key, base) in [("CPU", 85.0), ("Memory", 85.0), ("Wi-Fi", -75.0)] {
            let limit = defaults.object(forKey: "limit" + key) as? Double ?? base
            guard let v = key == "CPU" ? recentCPU : values[key], key == "Wi-Fi" ? v <= limit : v >= limit else { continue }
            out.append(key == "Wi-Fi" ? "Weak Wi-Fi \(Int(v)) dBm" : "\(key) \(Int(v))%")
        }
        // Swap is a small zRAM area that is normally full; only heavy paging is worth a warning.
        let paging = (values["Swap in/s"] ?? 0) + (values["Swap out/s"] ?? 0)
        if paging > 1500 { out.append("Heavy memory paging") }
        alerts = out
    }

    /// Every change re-verifies the TV's identity before it runs.
    func perform(_ change: Change) async {
        guard editable, let adb = bridge, let actions, let profile else { notice = "Controls are locked until the TV identity is verified."; return }
        busy = true; notice = "Checking the TV…"
        defer { busy = false; refresh = true }
        do {
            try await adb.verify(profile)
            if case let .installAPK(apk, url) = change {
                let out = try await Bridge.run(["-t", adb.target, "install", "-r", url.path], timeout: 600)
                guard out.contains("Success") else { throw Failure("Android refused the install: " + (out.lines.last ?? "unknown error")) }
                notice = "\(apk.label) \(apk.versionName) installed."
                reloadApps = true
            } else {
                notice = try await actions.perform(change, shell: adb.shell)
            }
            switch change {
            case .app, .trimCaches, .tuneUp: reloadApps = true
            default: break
            }
        } catch { notice = error.localizedDescription }
        let entry = change.title.replacingOccurrences(of: "?", with: "") + " · " + notice
        changes.insert(Date().formatted(date: .omitted, time: .standard) + " · " + entry, at: 0)
        health?.event("action", entry)
    }

    // MARK: Direct, non-destructive commands

    func send(_ command: String, done: String? = nil) async {
        guard online, let adb = bridge else { notice = "Connect to the TV first."; return }
        do { _ = try await adb.shell(command); if let done { notice = done } } catch { notice = error.localizedDescription }
    }
    /// Read-only probe whose output the caller shows (ping test, app details).
    func query(_ command: String) async -> String? {
        guard let adb = bridge else { return nil }
        return try? await adb.shell(command)
    }
    func press(_ key: RemoteKey) { remote.enqueue(key) }
    func type(_ text: String) {
        let safe = text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || " .,@-_".unicodeScalars.contains($0) }
        let escaped = String(String.UnicodeScalarView(safe)).replacingOccurrences(of: " ", with: "%s")
        guard !escaped.isEmpty else { return }
        Task { await remote.raw("input text '\(escaped)'") }
    }
    func open(_ screen: Screen) { Task { await send("am start -a \(screen.action)", done: "Opened \(screen.title) on the TV.") } }
    func launch(_ app: AppInfo) {
        guard app.package.isPackage else { return }
        Task { await send("monkey -p \(app.package) -c android.intent.category.LEANBACK_LAUNCHER 1", done: "Opening \(app.name) on the TV.") }
    }
    /// Cache-only clearing has no shell command on this firmware; the TV's App info screen has a Clear cache button.
    func openAppInfo(_ app: AppInfo, choose button: String = "Clear cache") {
        guard app.package.isPackage else { return }
        Task { await send("am start -a android.settings.APPLICATION_DETAILS_SETTINGS -d package:\(app.package)", done: "Opened \(app.name) App info on the TV. Choose \(button) there.") }
    }
    func loadDetail(_ app: AppInfo) {
        guard let adb = bridge, app.package.isPackage, appDetail[app.package] == nil else { return }
        Task {
            let out = (try? await adb.shell("dumpsys package \(app.package) | grep -E 'versionName=|firstInstallTime=|lastUpdateTime=|targetSdk=|codePath=' | head -6; dumpsys package \(app.package) | grep -cE 'android.permission.[A-Z_]+: granted=true'")) ?? ""
            appDetail[app.package] = out
        }
    }

    func wake() async {
        if online { await send("input keyevent 224", done: "Wake sent."); refresh = true; return }
        guard let tv = tv ?? fleet?.known.first else { notice = "No remembered TV. Connect once while the TV is on."; return }
        do {
            if let mac = tv.wake { try Wake.send(mac) }
            _ = try? await Bridge.run(["connect", tv.address], timeout: 6)
            await fleet?.list()
            if let line = fleet?.devices.first(where: { $0.hasPrefix(tv.address) }) {
                if bridge == nil || !online { start(line) }
                _ = try? await Bridge.run(["-s", tv.address, "shell", "input keyevent 224"], timeout: 6)
                notice = "Wake sent to \(tv.name)."
            } else {
                notice = tv.wake == nil ? "The TV isn't reachable and no wake address is saved." : "Wake-on-LAN packet sent. If nothing happens, turn on Remote Start (Sony) or Wake on LAN in the TV's network settings."
            }
        } catch { notice = error.localizedDescription }
    }

    // MARK: Screen capture

    func screenshot() async -> NSImage? {
        guard online, let adb = bridge else { notice = "Connect to the TV first."; return nil }
        do {
            let data = try await Bridge.runData(["-t", adb.target, "exec-out", "screencap", "-p"], timeout: 20)
            guard let image = NSImage(data: data) else { throw Failure("The TV returned no image.") }
            return image
        } catch { notice = error.localizedDescription; return nil }
    }
    /// Records to the TV's temp folder, copies to the Mac, then deletes it from the TV.
    func record(seconds: Int) async -> URL? {
        guard online, let adb = bridge else { notice = "Connect to the TV first."; return nil }
        let remote = "/data/local/tmp/tvscope-capture.mp4"
        let local = FileManager.default.temporaryDirectory.appendingPathComponent("TV-Recording-\(Int(Date().timeIntervalSince1970)).mp4")
        do {
            _ = try await Bridge.run(["-t", adb.target, "shell", "screenrecord --time-limit \(min(max(seconds, 3), 180)) \(remote)"], timeout: Double(seconds) + 30)
            _ = try await Bridge.run(["-t", adb.target, "pull", remote, local.path], timeout: 120)
            _ = try? await adb.shell("rm -f \(remote)")
            return local
        } catch { notice = error.localizedDescription; _ = try? await adb.shell("rm -f \(remote)"); return nil }
    }

    static let columns = ["CPU", "Memory", "Available MiB", "Swap", "Swap in/s", "Swap out/s", "Wi-Fi", "Link Mbps", "Download", "Upload", "Load", "I/O wait", "Temperature", "Bonded", "Storage free"]
    func csvLine(_ sample: Sample) -> String {
        ([sample.time.ISO8601Format()] + Self.columns.map { key in sample.values[key].map { String($0) } ?? "" }).joined(separator: ",")
    }
    func export() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "TVScope.csv"
        if panel.runModal() == .OK, let url = panel.url {
            do { try (["UTC," + Self.columns.joined(separator: ",")] + session).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8) }
            catch { notice = error.localizedDescription }
        }
    }
}
