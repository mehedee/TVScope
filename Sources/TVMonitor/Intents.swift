import AppIntents

/// Shortcuts and Siri actions. They act on the TV selected in TV-Monitor.
enum TVKeyEntity: String, AppEnum {
    case up, down, left, right, ok, back, home, playPause, volumeUp, volumeDown, mute
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Remote Button"
    static let caseDisplayRepresentations: [TVKeyEntity: DisplayRepresentation] = [
        .up: "Up", .down: "Down", .left: "Left", .right: "Right", .ok: "OK", .back: "Back", .home: "Home",
        .playPause: "Play/Pause", .volumeUp: "Volume Up", .volumeDown: "Volume Down", .mute: "Mute"]
    var key: RemoteKey {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .ok: .ok
        case .back: .back
        case .home: .home
        case .playPause: .play
        case .volumeUp: .volumeUp
        case .volumeDown: .volumeDown
        case .mute: .mute
        }
    }
}

@MainActor private func connectedTV() async throws -> Monitor {
    let fleet = Fleet.shared
    if fleet.monitors.isEmpty { await fleet.list(auto: true) }
    for _ in 0..<20 where !fleet.current.online { try await Task.sleep(for: .milliseconds(500)) }
    guard fleet.current.online else { throw Failure("TV-Monitor isn't connected to a TV.") }
    return fleet.current
}

struct TVStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get TV Status"
    static let description = IntentDescription("Reports CPU, memory, Wi-Fi and the app on screen for the selected TV.")
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let m = try await connectedTV()
        let v = m.values, r = m.report
        let text = "\(m.tv?.name ?? r.brandModel): CPU \(fmt(v["CPU"], "%", 0)), \(fmt(v["Available MiB"], " MB", 0)) memory free, Wi-Fi \(r.signal)" + (r.foreground.isPackage ? ", showing \(AppInfo.friendlyName(r.foreground))." : ".")
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

struct WakeTVIntent: AppIntent {
    static let title: LocalizedStringResource = "Wake TV"
    static let description = IntentDescription("Turns the selected TV's screen on, using Wake-on-LAN when it is in standby.")
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let fleet = Fleet.shared
        if fleet.monitors.isEmpty { await fleet.list(auto: true) }
        await fleet.current.wake()
        return .result(dialog: IntentDialog(stringLiteral: fleet.current.notice.isEmpty ? "Wake sent." : fleet.current.notice))
    }
}

struct StandbyTVIntent: AppIntent {
    static let title: LocalizedStringResource = "Put TV in Standby"
    static let description = IntentDescription("Turns the selected TV's screen off, like its power button.")
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await requestConfirmation(result: .result(dialog: "Put the TV in standby?"))
        let m = try await connectedTV()
        await m.perform(.power(.standby))
        return .result(dialog: IntentDialog(stringLiteral: m.notice))
    }
}

struct PressTVButtonIntent: AppIntent {
    static let title: LocalizedStringResource = "Press TV Remote Button"
    static let description = IntentDescription("Presses a remote button on the selected TV.")
    @Parameter(title: "Button") var button: TVKeyEntity
    @Parameter(title: "Times", default: 1, inclusiveRange: (1, 10)) var times: Int
    static var parameterSummary: some ParameterSummary { Summary("Press \(\.$button) \(\.$times) times") }
    @MainActor func perform() async throws -> some IntentResult {
        let m = try await connectedTV()
        m.remote.enqueue(button.key, count: times)
        return .result()
    }
}

struct PlayOnTVIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Link on TV"
    static let description = IntentDescription("Plays a YouTube link or a direct video, audio or picture link on the selected TV.")
    @Parameter(title: "Link") var link: URL
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let m = try await connectedTV()
        await m.media.play(link.absoluteString)
        return .result(dialog: IntentDialog(stringLiteral: m.media.status))
    }
}

struct TVShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TVStatusIntent(), phrases: ["How is my TV in \(.applicationName)", "Get TV status in \(.applicationName)"], shortTitle: "TV Status", systemImageName: "tv")
        AppShortcut(intent: WakeTVIntent(), phrases: ["Wake my TV with \(.applicationName)", "Turn on the TV with \(.applicationName)"], shortTitle: "Wake TV", systemImageName: "sun.max")
        AppShortcut(intent: StandbyTVIntent(), phrases: ["Put my TV to sleep with \(.applicationName)"], shortTitle: "TV Standby", systemImageName: "moon")
        AppShortcut(intent: PressTVButtonIntent(), phrases: ["Press a TV button with \(.applicationName)"], shortTitle: "Press Button", systemImageName: "av.remote")
        AppShortcut(intent: PlayOnTVIntent(), phrases: ["Play on TV with \(.applicationName)"], shortTitle: "Play on TV", systemImageName: "play.tv")
    }
}
