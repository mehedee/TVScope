import SwiftUI
import ServiceManagement
import UserNotifications
import MediaPlayer

/// All TVs: discovery, connection, selection, background mode, schedules and system integration.
@MainActor final class Fleet: ObservableObject {
    static let shared = Fleet()
    @Published var monitors = [Monitor]()
    @Published var selectedID: String? { didSet { updateModes(); UserDefaults.standard.set(selectedID, forKey: "selectedTV") } }
    @Published var devices = [String]()
    @Published var nearby = [Nearby]()
    @Published var scanning = false
    @Published var address = ""
    @Published var notice = ""
    @Published var busy = false
    @Published var known = [KnownTV]()
    @Published var schedules = [Schedule]()
    @Published var interval: Int = UserDefaults.standard.object(forKey: "interval") as? Int ?? 3 { didSet { UserDefaults.standard.set(interval, forKey: "interval") } }
    @Published var windowVisible = true { didSet { updateModes() } }
    let idle: Monitor
    private var ticker: Task<Void, Never>?

    init() {
        idle = Monitor(id: "idle")
        known = (UserDefaults.standard.data(forKey: "knownTVs").flatMap { try? JSONDecoder().decode([KnownTV].self, from: $0) } ?? []).sorted { $0.lastSeen > $1.lastSeen }
        schedules = (UserDefaults.standard.data(forKey: "schedules").flatMap { try? JSONDecoder().decode([Schedule].self, from: $0) } ?? [])
        idle.fleet = self
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                await self?.tick()
            }
        }
        MediaKeys.shared.fleet = self
    }

    var current: Monitor { monitors.first { $0.id == selectedID } ?? monitors.first ?? idle }

    func saveKnown() { if let data = try? JSONEncoder().encode(known) { UserDefaults.standard.set(data, forKey: "knownTVs") } }
    func forget(_ tv: KnownTV) {
        known.removeAll { $0 == tv }; saveKnown()
        if let m = monitors.first(where: { $0.profile == tv.fingerprint }) { disconnect(m) }
    }
    func saveSchedules() { if let data = try? JSONEncoder().encode(schedules) { UserDefaults.standard.set(data, forKey: "schedules") } }

    private func authorized(_ rows: [String]) -> [String] { rows.filter { $0.words.count > 1 && $0.words[1] == "device" && $0.contains("transport_id:") } }

    /// Launch: monitor every authorized TV, reconnect remembered ones, then discover the rest.
    func list(auto: Bool = false) async {
        do {
            var rows = try await Bridge.run(["devices", "-l"]).lines
            if auto {
                for tv in known.prefix(4) where !rows.contains(where: { $0.hasPrefix(tv.address) }) {
                    _ = try? await Bridge.run(["connect", tv.address], timeout: 6)
                }
                rows = try await Bridge.run(["devices", "-l"]).lines
            }
            devices = authorized(rows)
            // Restart a monitor whose transport changed (e.g. after a reconnect).
            for line in devices {
                guard let serial = line.words.first else { continue }
                if let m = monitors.first(where: { $0.id == serial }) {
                    if !m.online, m.status.hasPrefix("Offline") { m.start(line) }
                } else if auto || known.contains(where: { $0.address == serial }) {
                    start(line)
                }
            }
            if monitors.isEmpty {
                notice = rows.contains(where: { $0.contains("unauthorized") }) ? "Allow debugging on the TV, then refresh." : ""
                if auto { await discover() }
            }
        } catch { notice = error.localizedDescription }
    }

    @discardableResult func start(_ line: String) -> Monitor? {
        guard let serial = line.words.first else { return nil }
        let m = monitors.first { $0.id == serial } ?? Monitor(id: serial, fleet: self)
        if !monitors.contains(where: { $0 === m }) { monitors.append(m) }
        m.start(line)
        if selectedID == nil || !monitors.contains(where: { $0.id == selectedID }) {
            let preferred = UserDefaults.standard.string(forKey: "selectedTV")
            selectedID = monitors.first { $0.id == preferred }?.id ?? serial
        }
        updateModes()
        return m
    }
    func disconnect(_ m: Monitor) {
        m.end(); monitors.removeAll { $0 === m }
        if selectedID == m.id { selectedID = monitors.first?.id }
    }
    func select(_ m: Monitor) { selectedID = m.id }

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
                devices = authorized(try await Bridge.run(["devices", "-l"]).lines)
                if let row = devices.first(where: { $0.words.first == target }) {
                    if let m = start(row) { selectedID = m.id }
                    notice = ""
                    return
                }
                notice = "Select Allow on the TV's debugging prompt…"
                try await Task.sleep(for: .seconds(1.5))
            }
            throw Failure("No approval yet. Select Allow on the TV, then connect again.")
        } catch { notice = error.localizedDescription }
    }

    /// Selected TV samples live while the window is open; everything else samples once a minute.
    func updateModes() {
        for m in monitors { m.background = !(windowVisible && m.id == selectedID) }
    }

    // MARK: Background agent

    static var loginItemEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static func setLoginItem(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    // MARK: Schedules and weekly reports

    private func tick() async {
        let now = Date(), cal = Calendar.current
        let hour = cal.component(.hour, from: now), minute = cal.component(.minute, from: now), weekday = cal.component(.weekday, from: now)
        for i in schedules.indices where schedules[i].enabled && schedules[i].hour == hour && schedules[i].minute == minute && schedules[i].days.contains(weekday) {
            if let last = schedules[i].lastRun, now.timeIntervalSince(last) < 120 { continue }
            schedules[i].lastRun = now; saveSchedules()
            let s = schedules[i]
            guard let m = monitors.first(where: { $0.profile == s.fingerprint }) else {
                if s.action == .wake, let tv = known.first(where: { $0.fingerprint == s.fingerprint }), let mac = tv.wake { try? Wake.send(mac) }
                continue
            }
            await m.runScheduled(s.action)
        }
        for m in monitors { m.weeklyReportIfDue() }
    }
}

struct Schedule: Codable, Identifiable, Equatable {
    enum Action: String, Codable, CaseIterable { case standby = "Standby", wake = "Wake", freeIdle = "Free idle apps", tuneUp = "Tune-up" }
    var id = UUID()
    var fingerprint: String
    var action: Action
    var hour: Int
    var minute: Int
    /// Calendar weekdays, 1 = Sunday.
    var days: Set<Int>
    var enabled = true
    var lastRun: Date?
    var timeText: String { String(format: "%02d:%02d", hour, minute) }
    var daysText: String {
        if days.count == 7 { return "Every day" }
        if days == [2, 3, 4, 5, 6] { return "Weekdays" }
        if days == [1, 7] { return "Weekends" }
        let names = Calendar.current.shortWeekdaySymbols
        return days.sorted().map { names[$0 - 1] }.joined(separator: ", ")
    }
}

extension Monitor {
    /// Schedules were confirmed when created, so they run without a dialog; each run is logged.
    func runScheduled(_ action: Schedule.Action) async {
        health?.event("schedule", "Scheduled \(action.rawValue.lowercased()) ran")
        switch action {
        case .standby: await perform(.power(.standby))
        case .wake: await wake()
        case .freeIdle:
            let list = report.memoryPlan.filter { $0.verdict == .recommended }
            if !list.isEmpty { await perform(.freeMemory(list)) }
        case .tuneUp: await perform(.tuneUp(report.memoryPlan.filter { $0.verdict == .recommended }))
        }
        Notifier.post("schedule", "\(action.rawValue) ran on \(tv?.name ?? "the TV")", notice)
    }
}

// MARK: - Notifications

enum Notifier {
    private static var lastSent = [String: Date]()
    static func requestAccess() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
    /// Rate-limited to one notification per kind every 30 minutes. Each kind can be switched off in Settings.
    @MainActor static func post(_ kind: String, _ title: String, _ body: String) {
        guard Bundle.main.bundleIdentifier != nil, Bundle.main.bundlePath.hasSuffix(".app") else { return }
        guard UserDefaults.standard.object(forKey: "notify." + kind) as? Bool ?? true else { return }
        if let last = lastSent[kind], Date().timeIntervalSince(last) < 1800 { return }
        lastSent[kind] = Date()
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}

// MARK: - Media keys

/// Optional: the Mac's play/pause and next/previous keys control the TV.
@MainActor final class MediaKeys {
    static let shared = MediaKeys()
    weak var fleet: Fleet?
    private var registered = false
    func apply(_ on: Bool) {
        let center = MPRemoteCommandCenter.shared()
        if on && !registered {
            registered = true
            center.togglePlayPauseCommand.addTarget { [weak self] _ in self?.fleet?.current.press(.play); return .success }
            center.playCommand.addTarget { [weak self] _ in self?.fleet?.current.press(.play); return .success }
            center.pauseCommand.addTarget { [weak self] _ in self?.fleet?.current.press(.pause); return .success }
            center.nextTrackCommand.addTarget { [weak self] _ in self?.fleet?.current.press(.forward); return .success }
            center.previousTrackCommand.addTarget { [weak self] _ in self?.fleet?.current.press(.rewind); return .success }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: "TV-Monitor", MPMediaItemPropertyArtist: "Controls your TV"]
            MPNowPlayingInfoCenter.default().playbackState = .playing
        } else if !on && registered {
            registered = false
            for c in [center.togglePlayPauseCommand, center.playCommand, center.pauseCommand, center.nextTrackCommand, center.previousTrackCommand] { c.removeTarget(nil) }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            MPNowPlayingInfoCenter.default().playbackState = .stopped
        }
    }
}
