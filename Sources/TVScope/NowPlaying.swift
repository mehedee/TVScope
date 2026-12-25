import SwiftUI

/// What is on the TV right now. Titles show what people watch, so they are only ever displayed: never saved, exported or put in a report.
struct NowPlaying: Equatable {
    enum State: String { case playing = "Playing", paused = "Paused", loading = "Loading", open = "On screen" }
    let package: String
    var title: String?
    var detail: String?
    var state: State

    /// `lines` holds each media session's package, active, state and metadata lines, in that order.
    static func parse(_ lines: [String], foreground: String) -> NowPlaying? {
        var sessions = [NowPlaying](), package = "", active = false, state: State?
        for line in lines {
            if line.hasPrefix("package=") { package = String(line.dropFirst(8)); active = false; state = nil }
            else if line.hasPrefix("active=") { active = line == "active=true" }
            else if line.hasPrefix("state=PlaybackState") {
                switch line.match(#"(?<=\{state=)\d+"#) {
                case "3", "4", "5": state = .playing
                case "2": state = .paused
                case "6", "8": state = .loading
                default: state = nil
                }
            } else if line.hasPrefix("metadata:"), active, let state {
                let text = titles(line)
                sessions.append(.init(package: package, title: text.0, detail: text.1, state: state))
            }
        }
        // Sound can come from an app that isn't on screen, so anything playing wins over the app in front.
        if let session = sessions.first(where: { $0.state != .paused && $0.package == foreground }) ?? sessions.first(where: { $0.state != .paused })
            ?? sessions.first(where: { $0.package == foreground }) { return session }
        return foreground.isPackage ? .init(package: foreground, state: .open) : nil
    }
    /// Android prints "description=Title, Subtitle, Description" unescaped, so a comma inside the title is kept with the title.
    private static func titles(_ line: String) -> (String?, String?) {
        guard let range = line.range(of: "description=") else { return (nil, nil) }
        var parts = line[range.upperBound...].components(separatedBy: ", ")
        if parts.count >= 3 { parts.removeLast() }
        func text(_ s: String) -> String? { s.clean.isEmpty || s.clean == "null" ? nil : s.clean }
        let detail = parts.count > 1 ? text(parts.removeLast()) : nil
        return (text(parts.joined(separator: ", ")), detail)
    }
}

/// Time an app was on screen, counted by Android since `screenTimeSince`.
func screenTime(_ seconds: Double) -> String { seconds < 60 ? "Under 1 min" : seconds < 3600 ? "\(Int(seconds / 60)) min" : uptime(seconds / 3600) }

extension Report {
    /// "Volume 32 of 100", or nil when the TV doesn't report it.
    var volume: String? {
        guard let now = Int(val("volume", "streamVolume:")), let top = Int(val("volume", "Max:")), top > 0 else { return nil }
        return val("volume", "Muted:") == "true" ? "Muted" : "Volume \(now) of \(top)"
    }
    mutating func updateScreenTime() {
        let lines = self["usage"].lines
        screenTimeSince = lines.first?.match(#"(?<=beginTime=)\d+"#).flatMap(Double.init).map { Date(timeIntervalSince1970: $0 / 1000) }
        screenTime = [:]
        for w in lines.dropFirst().map(\.words) where w.count == 2 { if let ms = Double(w[1]), ms > 0 { screenTime[w[0]] = ms / 1000 } }
    }
}

extension Monitor {
    /// Sends a key, then re-reads the TV so the card shows the result.
    func pressAndCheck(_ key: RemoteKey) {
        press(key)
        Task { try? await Task.sleep(for: .milliseconds(900)); refresh = true }
    }
}

struct NowPlayingCard: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let r = m.report, awake = m.online && (r.power == "Awake" || r.power == missing), now = awake ? r.nowPlaying : nil
        FitStack(alignment: .center) {
            HStack(spacing: 16) {
                if let now { AppTile(name: AppInfo.friendlyName(now.package), package: now.package, size: 56) }
                else { Image(systemName: awake ? "tv" : "moon.zzz").font(.system(size: 30)).foregroundStyle(.secondary).frame(width: 56, height: 56) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline(now, r)).font(.title2.weight(.semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(caption(now, r)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                if let now, now.state != .open {
                    let playing = now.state != .paused
                    key(playing ? .pause : .play, playing ? "Pause" : "Play")
                }
                key(.volumeDown, "Volume down"); key(.mute, "Mute or unmute"); key(.volumeUp, "Volume up")
            }.disabled(!m.online)
        }.card()
    }
    private func key(_ key: RemoteKey, _ label: String) -> some View {
        Button { m.pressAndCheck(key) } label: { Image(systemName: key.symbol).font(.title3).frame(width: 42, height: 42).contentShape(Circle()) }
            .buttonStyle(PressStyle()).glass(in: Circle()).help(label).accessibilityLabel(label)
    }
    private func headline(_ now: NowPlaying?, _ r: Report) -> String {
        guard m.online else { return "TV is offline" }
        if let now { return now.title ?? (now.package == r.home ? "Home screen" : AppInfo.friendlyName(now.package)) }
        return r.power == missing || r.power == "Awake" ? "Nothing reported yet" : r.power == "Screen saver" ? "Screen saver is on" : r.power
    }
    private func caption(_ now: NowPlaying?, _ r: Report) -> String {
        guard m.online else { return "Wake it from the Remote page." }
        return [now?.title == nil ? nil : AppInfo.friendlyName(now!.package), now?.state.rawValue, r.volume].compactMap { $0 }.joined(separator: " · ")
    }
}
