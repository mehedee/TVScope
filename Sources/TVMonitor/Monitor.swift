import SwiftUI

// MARK: - Editable TV settings

enum Option: String, CaseIterable, Identifiable {
    case window = "window_animation_scale", transition = "transition_animation_scale", duration = "animator_duration_scale"
    case cec = "hdmi_control_enabled", standby = "hdmi_control_auto_device_off_enabled", systemAudio = "hdmi_system_audio_control_enabled"
    case sounds = "sound_effects_enabled", font = "font_scale"
    case screenOff = "screen_off_timeout", screensaver = "screensaver_enabled", sleep = "sleep_timeout"
    var id: String { rawValue }
    var namespace: String {
        switch self {
        case .font, .sounds, .screenOff: "system"
        case .screensaver, .sleep: "secure"
        default: "global"
        }
    }
    var category: String {
        switch self {
        case .window, .transition, .duration: "Performance"
        case .cec, .standby, .systemAudio: "HDMI & BRAVIA Sync"
        case .sounds: "Sound"
        case .font: "Accessibility"
        case .screenOff, .screensaver, .sleep: "Power & screen saver"
        }
    }
    var title: String {
        switch self {
        case .window: "Window animation speed"
        case .transition: "Transition animation speed"
        case .duration: "Animator duration"
        case .cec: "BRAVIA Sync (HDMI-CEC)"
        case .standby: "Turn off linked HDMI devices with TV"
        case .systemAudio: "HDMI system audio control"
        case .sounds: "Menu sound effects"
        case .font: "Text size"
        case .screenOff: "Start screen saver after"
        case .screensaver: "Screen saver"
        case .sleep: "Android sleep timeout"
        }
    }
    var detail: String {
        switch self {
        case .window, .transition, .duration: "Lower values make menus feel faster. 0 turns animation off; 1× is Android's default."
        case .cec: "Lets the TV and HDMI devices control each other's power, input and volume."
        case .standby: "When the TV goes to standby, connected HDMI devices follow."
        case .systemAudio: "Routes volume control to a soundbar or receiver over HDMI."
        case .sounds: "Click sounds when you move around TV menus."
        case .font: "Scales text in Android menus and many apps."
        case .screenOff: "Idle time before Android starts the screen saver."
        case .screensaver: "Shows the ambient screen saver when the TV is idle."
        case .sleep: "Idle time before Android puts the TV to sleep. Sony's own Idle TV standby may act first."
        }
    }
    var choices: [(String, String)] {
        switch self {
        case .window, .transition, .duration: [("0", "Off"), ("0.5", "0.5×"), ("1", "1×"), ("1.5", "1.5×"), ("2", "2×")]
        case .cec, .standby, .systemAudio, .sounds, .screensaver: [("0", "Off"), ("1", "On")]
        case .font: [("0.85", "Small"), ("1.0", "Default"), ("1.15", "Large"), ("1.3", "Largest")]
        case .screenOff: [("300000", "5 min"), ("600000", "10 min"), ("900000", "15 min"), ("1800000", "30 min"), ("3600000", "1 h")]
        case .sleep: [("1800000", "30 min"), ("3600000", "1 h"), ("7200000", "2 h"), ("14400000", "4 h"), ("28800000", "8 h")]
        }
    }
    func label(_ raw: String) -> String {
        choices.first { Double($0.0) == Double(raw) }?.1 ?? (raw == missing ? missing : raw)
    }
    static var reads: String {
        allCases.map { "echo \"\($0.rawValue): $(settings get \($0.namespace) \($0.rawValue))\"" }.joined(separator: "; ")
    }
}

// MARK: - Confirmed changes

enum AppAction: String {
    case forceStop = "Force stop", clearData = "Clear data", disable = "Disable", enable = "Enable", restore = "Restore for this user", redisable = "Disable again"
}
enum PowerAction: String { case standby = "Standby", reboot = "Restart" }

/// Packages that must never be disabled, cleared or stopped from the app, whatever the control level.
let hardProtected: Set<String> = ["android", "com.android.systemui", "com.android.shell", "com.android.tv.settings", "com.android.providers.settings",
    "com.android.phone", "com.google.android.gms", "com.google.android.gsf", "com.android.packageinstaller", "com.android.permissioncontroller",
    "com.android.inputdevices", "com.android.bluetooth", "com.android.networkstack", "com.android.providers.tv", "com.android.vending",
    "com.android.tv.frameworkpackagestubs", "com.android.se", "com.google.android.tvlauncher", "com.google.android.apps.tv.launcherx"]

enum Change: Identifiable {
    case stop(TaskRow, Bool)
    case setting(Option, String, String, Bool)
    case app(AppAction, AppInfo)
    case freeMemory([MemoryCandidate])
    case power(PowerAction)
    case trimCaches
    var id: String { command }
    var command: String {
        switch self {
        case let .stop(row, force): return "am \(force ? "force-stop" : "kill") --user 0 \(row.name)"
        case let .setting(option, _, value, _): return "settings put \(option.namespace) \(option.rawValue) \(value)"
        case let .app(action, app):
            switch action {
            case .forceStop: return "am force-stop --user 0 \(app.package)"
            case .clearData: return "pm clear --user 0 \(app.package)"
            case .disable, .redisable: return "pm disable-user --user 0 \(app.package)"
            case .enable: return "pm enable --user 0 \(app.package)"
            case .restore: return "cmd package install-existing --user 0 \(app.package)"
            }
        case let .freeMemory(list): return list.map { "am kill --user 0 \($0.package)" }.joined(separator: "; ")
        case .power(.standby): return "input keyevent 223"
        case .power(.reboot): return "reboot"
        case .trimCaches: return "pm trim-caches 999G"
        }
    }
    var title: String {
        switch self {
        case let .stop(row, force): return "\(force ? "Force stop" : "Stop") \(AppInfo.friendlyName(row.name.packagePart))?"
        case let .setting(option, _, value, restore): return restore ? "Restore \(option.title)?" : "Set \(option.title) to \(option.label(value))?"
        case let .app(action, app): return "\(action.rawValue) \(app.name)?"
        case let .freeMemory(list): return "Free memory from \(list.count) app\(list.count == 1 ? "" : "s")?"
        case .power(.standby): return "Put the TV in standby?"
        case .power(.reboot): return "Restart the TV?"
        case .trimCaches: return "Clear cached files for all apps?"
        }
    }
    var warning: String {
        switch self {
        case let .stop(_, force): return force ? "Force stop can interrupt downloads and notifications until you reopen the app." : "Android may stop background work or restart this app."
        case let .setting(option, old, value, _): return "\(option.title) changes from \(option.label(old)) to \(option.label(value)). The original is saved on this Mac so you can restore it."
        case let .app(action, _):
            switch action {
            case .forceStop: return "The app closes immediately. Unsaved progress in it may be lost."
            case .clearData: return "This permanently deletes the app's data on the TV: sign-ins, settings, downloads and offline content. It cannot be undone."
            case .disable, .redisable: return "The app disappears from the TV until you enable it again. Other features that depend on it may stop working."
            case .enable: return "Android re-enables the app. Firmware may disable it again, and region-locked services may still refuse to play."
            case .restore: return "Reinstalls the preinstalled copy for this user. No download is needed."
            }
        case let .freeMemory(list): return "Android stops only background processes of these apps. Reopening them later takes a little longer.\n\n" + list.map(\.name).joined(separator: ", ")
        case .power(.standby): return "The screen turns off. Monitoring pauses until you wake the TV."
        case .power(.reboot): return "Android restarts. Anything playing stops and the connection drops for about a minute."
        case .trimCaches: return "Deletes temporary cached files of every app. Apps rebuild them as needed; sign-ins and settings are kept."
        }
    }
    var destructive: Bool {
        switch self {
        case .app(.enable, _), .app(.restore, _), .setting: false
        default: true
        }
    }
}

struct Actions {
    let defaults: UserDefaults
    let device: String
    func key(_ option: Option) -> String { "original.\(device).\(option.rawValue)" }
    func original(_ option: Option) -> String? { defaults.string(forKey: key(option)) }
    func appKey(_ package: String) -> String { "appstate.\(device).\(package)" }
    /// "enabled-by-user": we re-enabled a disabled app. Used for restore and re-disable detection.
    func appNote(_ package: String) -> String? { defaults.string(forKey: appKey(package)) }

    func perform(_ change: Change, shell: (String) async throws -> String) async throws -> String {
        switch change {
        case let .setting(option, old, new, restore):
            let read = "settings get \(option.namespace) \(option.rawValue)"
            let number = #"^-?[0-9]+(\.[0-9]+)?$"#
            guard old.match(number) != nil, new.match(number) != nil,
                  restore ? original(option) == new : option.choices.contains(where: { $0.0 == new }),
                  try await shell(read).clean == old else { throw Failure("The value changed on the TV. Refresh before editing.") }
            if original(option) == nil { defaults.set(old, forKey: key(option)) }
            guard original(option) != nil else { throw Failure("Could not save the original value.") }
            _ = try await shell(change.command)
            let actual = try await shell(read).clean
            guard actual == new else { throw Failure("The TV did not keep the new value. The original is saved for restore.") }
            if restore { defaults.removeObject(forKey: key(option)) }
            return "\(option.title) is now \(option.label(actual))"
        case let .stop(row, _):
            var fresh = Report()
            try await fresh.ingest(shell(Bridge.fast + "\n" + Bridge.tasks))
            guard fresh.allowed(row), let state = try await shell("cmd activity get-uid-state \(row.uid)").words.first.flatMap(Int.init),
                  (16...19).contains(state) else { throw Failure("This app became active or protected. Nothing was stopped.") }
            let before = fresh.sample.values["Available MiB"]
            _ = try await shell(change.command)
            try await Task.sleep(for: .seconds(2))
            try await fresh.ingest(shell(Bridge.fast + "\n" + Bridge.tasks))
            let after = fresh.sample.values["Available MiB"]
            let result = fresh.processes.first(where: { $0.name == row.name }).map { $0.id == row.id ? "Still running" : "Restarted by Android" } ?? "Stopped"
            return "\(result) · available memory \(fmt(before, " MiB", 0)) → \(fmt(after, " MiB", 0))"
        case let .app(action, app):
            guard app.package.isPackage, !hardProtected.contains(app.package) else { throw Failure("\(app.name) is protected.") }
            let disabledNow = try await shell("pm list packages -d --user 0").lines.contains("package:" + app.package)
            switch action {
            case .enable: guard disabledNow else { throw Failure("\(app.name) is already enabled.") }
            case .disable, .redisable: guard !disabledNow else { throw Failure("\(app.name) is already disabled.") }
            default: break
            }
            let output = try await shell(change.command)
            let disabledAfter = try await shell("pm list packages -d --user 0").lines.contains("package:" + app.package)
            switch action {
            case .enable:
                guard !disabledAfter else { throw Failure("Android refused to enable \(app.name). Its firmware lock could not be bypassed.") }
                defaults.set("enabled-by-user", forKey: appKey(app.package))
                return "\(app.name) enabled. Check that it opens on the TV."
            case .disable, .redisable:
                guard disabledAfter else { throw Failure("Android refused to disable \(app.name).") }
                defaults.removeObject(forKey: appKey(app.package))
                return "\(app.name) disabled."
            case .clearData:
                guard output.contains("Success") else { throw Failure("Android did not confirm clearing \(app.name).") }
                return "\(app.name) data cleared."
            case .forceStop:
                let still = try await shell("pidof \(app.package) || true").clean
                return still.isEmpty ? "\(app.name) stopped." : "\(app.name) was restarted by Android."
            case .restore:
                guard output.localizedCaseInsensitiveContains("installed") || output.contains("Success") else { throw Failure("Android could not restore \(app.name).") }
                return "\(app.name) restored for this user."
            }
        case let .freeMemory(list):
            var fresh = Report()
            try await fresh.ingest(shell(Bridge.fast + "\n" + Bridge.tasks + "\n" + Bridge.detail))
            let plan = Dictionary(uniqueKeysWithValues: fresh.memoryPlan.map { ($0.package, $0) })
            let safe = list.filter { plan[$0.package].map { $0.verdict != .protected } ?? false }.filter { $0.package.isPackage && !hardProtected.contains($0.package) }
            guard !safe.isEmpty else { throw Failure("Those apps became active or protected. Nothing was stopped.") }
            let before = fresh.sample.values["Available MiB"]
            _ = try await shell(safe.map { "am kill --user 0 \($0.package)" }.joined(separator: "; "))
            try await Task.sleep(for: .seconds(3))
            try await fresh.ingest(shell(Bridge.fast))
            let after = fresh.sample.values["Available MiB"]
            let skipped = list.count - safe.count
            let gain = (after ?? 0) - (before ?? 0)
            return "Freed memory from \(safe.count) app\(safe.count == 1 ? "" : "s")\(skipped > 0 ? " (\(skipped) skipped, now active)" : "") · available \(fmt(before, " MiB", 0)) → \(fmt(after, " MiB", 0))\(gain > 0 ? " (+\(Int(gain)) MiB)" : ""). Android may refill memory as apps restart."
        case .power(.standby):
            _ = try await shell(change.command)
            return "Standby requested. Use Wake to turn the TV back on."
        case .power(.reboot):
            _ = try? await shell(change.command)
            return "Restart requested. TV-Monitor reconnects when the TV is back."
        case .trimCaches:
            let before = try await shell("dumpsys diskstats | grep '^App Cache Size'").words.last.flatMap(Double.init)
            _ = try await shell(change.command)
            return "Cached files cleared. Android reported \(bytes(before)) of cache before clearing; sizes refresh in a few minutes."
        }
    }
}

// MARK: - Remembered TVs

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

// MARK: - Monitor

@MainActor final class Monitor: ObservableObject {
    @Published var report = Report()
    @Published var history = [Sample]()
    @Published var devices = [String]()
    @Published var nearby = [Nearby]()
    @Published var scanning = false
    @Published var address = ""
    @Published var status = "Looking for TVs…"
    @Published var busy = false
    @Published var paused = false
    @Published var online = false
    @Published var notice = ""
    @Published var pending: Change?
    @Published var changes = [String]()
    @Published var interval = 3
    @Published var refresh = true
    @Published var reloadApps = false
    @Published var session = [String]()
    @Published var alerts = [String]()
    @Published var profile: String?
    @Published var known = [KnownTV]()
    @Published var redisabled = [String]()
    @Published var appDetail = [String: String]()
    @AppStorage("controlLevel") var levelRaw = ControlLevel.standard.rawValue
    private var bridge: Bridge?
    private var loop: Task<Void, Never>?
    private var generation = UUID()
    private var connectedAddress: String?
    var level: ControlLevel { ControlLevel(rawValue: levelRaw) ?? .standard }
    var actions: Actions? { profile.map { Actions(defaults: .standard, device: $0) } }
    var editable: Bool { online && !busy && !paused && profile != nil }
    var values: [String: Double] { report.sample.values }
    var current: KnownTV? { known.first { $0.fingerprint == profile } }

    init() { loadKnown() }

    func loadKnown() {
        known = (UserDefaults.standard.data(forKey: "knownTVs").flatMap { try? JSONDecoder().decode([KnownTV].self, from: $0) } ?? [])
            .sorted { $0.lastSeen > $1.lastSeen }
    }
    func saveKnown() {
        if let data = try? JSONEncoder().encode(known) { UserDefaults.standard.set(data, forKey: "knownTVs") }
    }
    func forget(_ tv: KnownTV) { known.removeAll { $0 == tv }; saveKnown() }

    /// Launch flow: one authorized TV → monitor it. Otherwise reconnect remembered TVs, then discover.
    func list(auto: Bool = false) async {
        do {
            let rows = try await Bridge.run(["devices", "-l"]).lines
            devices = rows.filter { $0.words.count > 1 && $0.words[1] == "device" && $0.contains("transport_id:") }
            if auto, bridge == nil {
                if devices.count == 1, let line = devices.first { start(line); return }
                for tv in known.prefix(3) {
                    _ = try? await Bridge.run(["connect", tv.address], timeout: 6)
                }
                let again = try await Bridge.run(["devices", "-l"]).lines
                devices = again.filter { $0.words.count > 1 && $0.words[1] == "device" && $0.contains("transport_id:") }
                if let line = devices.first(where: { line in known.contains { line.hasPrefix($0.address) } }) ?? (devices.count == 1 ? devices.first : nil) { start(line); return }
                await discover()
            }
            if bridge == nil {
                status = rows.contains(where: { $0.contains("unauthorized") }) ? "Allow debugging on the TV, then refresh." : "Choose a TV to start monitoring."
            }
        } catch { status = error.localizedDescription }
    }

    func discover() async {
        guard !scanning else { return }
        scanning = true; defer { scanning = false }
        var found = await Discovery.mdns()
        let scanned = await Discovery.scan()
        for hit in scanned where !found.contains(where: { $0.host == hit.host }) { found.append(hit) }
        nearby = found
    }

    func connect(_ target: String? = nil, code: String? = nil) async {
        guard let target = Bridge.endpoint((target ?? address).clean) else { notice = "Enter the TV's IP address, for example 192.168.1.20."; return }
        busy = true; defer { busy = false }
        do {
            if let code {
                guard code.match("^[0-9]{6}$") != nil else { throw Failure("Enter the six-digit pairing code.") }
                let response = try await Bridge.run(["pair", target], input: code)
                notice = response.contains("Successfully paired") ? "Paired. Now connect using the port shown under Wireless debugging." : "Pairing failed. Check the code and port."
                return
            }
            let response = try await Bridge.run(["connect", target])
            if response.contains("failed") || response.contains("refused") { throw Failure("The TV refused the connection. Turn on USB or Wireless debugging in Developer options.") }
            for _ in 0..<20 {
                await list()
                if let row = devices.first(where: { $0.words.first == target }) { start(row); return }
                status = "Select Allow on the TV's debugging prompt…"
                try await Task.sleep(for: .seconds(1.5))
            }
            throw Failure("No approval yet. Select Allow on the TV, then connect again.")
        } catch { notice = error.localizedDescription }
    }

    func end() {
        generation = UUID(); loop?.cancel(); loop = nil; bridge = nil; profile = nil; online = false; paused = false
        history = []; report = Report(); session = []; changes = []; pending = nil; alerts = []; notice = ""; status = "Monitoring stopped"
        appDetail = [:]; redisabled = []
    }

    func start(_ line: String) {
        guard let id = line.match(#"(?<=transport_id:)[0-9]+"#) else { return }
        end(); let token = generation, adb = Bridge(target: id)
        bridge = adb; status = "Reading TV…"; connectedAddress = line.words.first
        loop = Task {
            var detail = Date.distantPast, tasks = Date.distantPast, failures = 0
            if let fp = try? await adb.fingerprint(), token == generation { profile = fp }
            while !Task.isCancelled {
                if paused || busy { try? await Task.sleep(for: .milliseconds(400)); continue }
                let full = refresh || Date().timeIntervalSince(detail) > 15
                let jobs = full || Date().timeIntervalSince(tasks) > 5
                let inventory = report.inventoryTime == nil || reloadApps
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
                    var next = report
                    try next.ingest(output)
                    if full { detail = Date() }
                    if jobs { tasks = Date() }
                    report = next; history.append(next.sample)
                    if history.count > 240 { history.removeFirst() }
                    if session.count < 3600 { session.append(csvLine(next.sample)) }
                    if inventory { checkRedisabled() }
                    remember()
                    checkAlerts()
                    online = true; failures = 0; status = "Live"
                } catch {
                    guard token == generation else { return }
                    online = false; failures += 1; refresh = true
                    status = "Reconnecting · " + error.localizedDescription
                    if failures >= 3 {
                        status = report.val("power", "mWakefulness=") == "Asleep" ? "TV in standby · Wake it from Power" : "Offline · Reconnect from Devices"
                        if let address = connectedAddress { _ = try? await Bridge.run(["connect", address], timeout: 6) }
                        if failures >= 40 { return }
                        try? await Task.sleep(for: .seconds(5))
                        continue
                    }
                }
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func remember() {
        guard let profile, let address = connectedAddress, Bridge.endpoint(address) != nil else { return }
        let wake = report.val("wake").lowercased()
        var tv = known.first { $0.fingerprint == profile } ?? KnownTV(fingerprint: profile, model: report.model, address: address, wake: nil, name: "Living Room TV", lastSeen: Date())
        let validWake = Wake.packet(wake) != nil ? wake : tv.wake
        guard tv.address != address || tv.wake != validWake || tv.model != report.model || Date().timeIntervalSince(tv.lastSeen) > 300 else { return }
        tv.address = address; tv.wake = validWake; tv.model = report.model; tv.lastSeen = Date()
        known.removeAll { $0.fingerprint == profile }; known.insert(tv, at: 0); saveKnown()
    }

    private func checkRedisabled() {
        guard let actions else { return }
        let disabled = Set(report["disabled"].lines.map { $0.replacingOccurrences(of: "package:", with: "") })
        redisabled = disabled.filter { actions.appNote($0) == "enabled-by-user" }.sorted()
        if !redisabled.isEmpty { notice = "Firmware disabled \(redisabled.map(AppInfo.friendlyName).joined(separator: ", ")) again after you enabled it." }
    }

    func checkAlerts() {
        let defaults = UserDefaults.standard
        let rules = [("CPU", 85.0), ("Memory", 85.0), ("Wi-Fi", -75.0), ("Temperature", 75.0)]
        alerts = rules.compactMap { key, base in
            let limit = defaults.object(forKey: "limit" + key) as? Double ?? base
            guard let v = values[key], key == "Wi-Fi" ? v <= limit : v >= limit else { return nil }
            return key == "Wi-Fi" ? "Weak Wi-Fi \(Int(v)) dBm" : "\(key) \(Int(v))%"
        }
    }

    /// Every confirmed change re-verifies the TV's identity before it runs.
    func perform(_ change: Change) async {
        guard editable, let adb = bridge, let actions, let profile else { notice = "Controls are locked until the TV identity is verified."; return }
        busy = true; notice = "Checking the TV…"
        defer { busy = false; refresh = true }
        do {
            try await adb.verify(profile)
            notice = try await actions.perform(change, shell: adb.shell)
            if case .app = change { reloadApps = true }
            if case .trimCaches = change { reloadApps = true }
        } catch { notice = error.localizedDescription }
        changes.insert(Date().formatted(date: .omitted, time: .standard) + " · " + change.title.replacingOccurrences(of: "?", with: "") + " · " + notice, at: 0)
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
    func press(_ key: RemoteKey) { Task { await send("input keyevent \(key.rawValue)") } }
    func type(_ text: String) {
        let safe = text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || " .,@-_".unicodeScalars.contains($0) }
        let escaped = String(String.UnicodeScalarView(safe)).replacingOccurrences(of: " ", with: "%s")
        guard !escaped.isEmpty else { return }
        Task { await send("input text '\(escaped)'") }
    }
    func open(_ screen: Screen) { Task { await send("am start -a \(screen.action)", done: "Opened \(screen.title) on the TV.") } }
    func launch(_ app: AppInfo) {
        guard app.package.isPackage else { return }
        Task { await send("monkey -p \(app.package) -c android.intent.category.LEANBACK_LAUNCHER 1", done: "Opening \(app.name) on the TV.") }
    }
    /// Cache-only clearing has no shell command on this firmware; the TV's App info screen has a Clear cache button.
    func openAppInfo(_ app: AppInfo) {
        guard app.package.isPackage else { return }
        Task { await send("am start -a android.settings.APPLICATION_DETAILS_SETTINGS -d package:\(app.package)", done: "Opened \(app.name) App info on the TV. Choose Clear cache there.") }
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
        guard let tv = current ?? known.first else { notice = "No remembered TV. Connect once while the TV is on."; return }
        do {
            if let mac = tv.wake { try Wake.send(mac) }
            _ = try? await Bridge.run(["connect", tv.address], timeout: 6)
            await list()
            if let line = devices.first(where: { $0.hasPrefix(tv.address) }) {
                if bridge == nil { start(line) }
                _ = try? await Bridge.run(["-s", tv.address, "shell", "input keyevent 224"], timeout: 6)
                notice = "Wake sent to \(tv.name)."
            } else {
                notice = tv.wake == nil ? "The TV isn't reachable and no wake address is saved." : "Wake-on-LAN packet sent. If nothing happens, turn on Settings → Network & Internet → Remote Start on the TV."
            }
        } catch { notice = error.localizedDescription }
    }

    static let columns = ["CPU", "Memory", "Available MiB", "Swap", "Wi-Fi", "Link Mbps", "Download", "Upload", "Load", "I/O wait", "Temperature", "Bonded", "Storage free"]
    func csvLine(_ sample: Sample) -> String {
        ([sample.time.ISO8601Format()] + Self.columns.map { key in sample.values[key].map { String($0) } ?? "" }).joined(separator: ",")
    }
    func export() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "TV-Monitor.csv"
        if panel.runModal() == .OK, let url = panel.url {
            do { try (["UTC," + Self.columns.joined(separator: ",")] + session).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8) }
            catch { notice = error.localizedDescription }
        }
    }
}
