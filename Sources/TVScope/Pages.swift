import SwiftUI
import Charts
import UniformTypeIdentifiers

// MARK: - Play on TV

struct PlayView: View {
    @EnvironmentObject var m: Monitor
    var body: some View { PlayBody(media: m.media) }
}

struct PlayBody: View {
    @EnvironmentObject var m: Monitor
    @ObservedObject var media: MediaController
    @State var link = ""
    @State var dropping = false
    @State var apk: (APKInfo, URL)?
    @AppStorage("playerPreference") var preference = PlayerPreference.automatic.rawValue
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "Play a link", symbol: "link")
                    HStack {
                        TextField("YouTube link, or a direct video, audio or picture link (.mp4, .m3u8, .mp3…)", text: $link)
                            .textFieldStyle(.roundedBorder).onSubmit(play)
                        Button("Paste") { link = NSPasteboard.general.string(forType: .string) ?? link }
                        Button("Play on TV", action: play).buttonStyle(.borderedProminent).disabled(link.isEmpty || !m.online)
                    }
                    if let route = media.route { Label("Route: " + route.label, systemImage: "arrow.triangle.branch").font(.caption).foregroundStyle(.secondary) }
                    if !media.status.isEmpty { Text(media.status).font(.callout).textSelection(.enabled) }
                    if !media.recent.isEmpty {
                        DisclosureGroup("Recent links") {
                            ForEach(media.recent, id: \.self) { item in
                                HStack {
                                    Text(item).lineLimit(1).truncationMode(.middle).font(.caption.monospaced())
                                    Spacer()
                                    Button("Play") { link = item; play() }.controlSize(.small)
                                }
                            }
                            Button("Clear recent links") { media.clearRecent() }.buttonStyle(.link)
                        }
                    }
                }.card()

                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "Now playing", symbol: "play.circle")
                        if media.cast == nil, m.online, let now = m.report.nowPlaying, now.state != .open {
                            Text(now.title ?? AppInfo.friendlyName(now.package)).fontWeight(.medium).lineLimit(2)
                            Text(AppInfo.friendlyName(now.package) + " · " + now.state.rawValue).font(.caption).foregroundStyle(.secondary)
                        }
                        if let cast = media.cast { CastStatus(cast: cast) } else { Text("Media controls work for anything playing on the TV.").font(.caption).foregroundStyle(.secondary) }
                        HStack(spacing: 10) {
                            control("gobackward.10", "back10"); control("play.fill", "play"); control("pause.fill", "pause"); control("goforward.30", "fwd30"); control("stop.fill", "stop")
                        }
                        if let serving = media.serving { Label("Sharing \(serving) from this Mac", systemImage: "externaldrive.connected.to.line.below").font(.caption).foregroundStyle(.secondary) }
                    }.card().frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "Player", symbol: "tv")
                        Picker("Play with", selection: $preference) { ForEach(PlayerPreference.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                        Text("Automatic uses the TV's Cast player when available (best for live streams), YouTube links open the YouTube app, and other links fall back to the TV's video player.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.card().frame(maxWidth: .infinity)
                }

                VStack(spacing: 10) {
                    Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 34)).foregroundStyle(dropping ? Tint.cpu : .secondary)
                    Text("Drop a video, song or photo from your Mac to play it on the TV").font(.headline)
                    Text("Or drop an .apk file to install an app. Files are shared over a temporary, private link that only this TV can open, and sharing stops when you press Stop.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Choose File…") { choose() }.disabled(!m.online)
                }
                .frame(maxWidth: .infinity, minHeight: 170)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6])).foregroundStyle(dropping ? Tint.cpu : .secondary.opacity(0.4)))
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first else { return false }
                    handle(url); return true
                } isTargeted: { dropping = $0 }

                if let (info, url) = apk { APKCard(info: info, url: url) { apk = nil } }
            }.padding(.bottom, 20)
        }
    }
    func play() { let text = link; Task { await media.play(text) } }
    func control(_ symbol: String, _ action: String) -> some View {
        Button { Task { await media.control(action) } } label: { Image(systemName: symbol).frame(width: 34, height: 26) }.buttonStyle(.bordered).disabled(!m.online)
    }
    func choose() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.movie, .audio, .image, UTType(filenameExtension: "apk") ?? .data]
        if panel.runModal() == .OK, let url = panel.url { handle(url) }
    }
    func handle(_ url: URL) {
        if url.pathExtension.lowercased() == "apk" {
            do { apk = (try APKReader.read(url), url) } catch { m.notice = error.localizedDescription }
        } else {
            Task { await media.play(file: url) }
        }
    }
}

struct CastStatus: View {
    @ObservedObject var cast: CastSession
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(cast.title ?? "Cast").font(.headline).lineLimit(1)
            HStack {
                Pill(text: cast.state, color: cast.state == "Playing" ? Tint.good : .secondary)
                Text(time(cast.position) + (cast.duration.map { " / " + time($0) } ?? "")).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
    func time(_ s: Double) -> String { let t = Int(s); return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60) }
}

/// Shows what an APK declares before installing it.
struct APKCard: View {
    @EnvironmentObject var m: Monitor
    let info: APKInfo
    let url: URL
    let dismiss: () -> Void
    var body: some View {
        let installed = m.report.apps.first { $0.package == info.package }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                AppTile(name: info.label, package: info.package, size: 44)
                VStack(alignment: .leading) {
                    Text(info.label).font(.title3.bold())
                    Text(info.package).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close", action: dismiss).buttonStyle(.borderless)
            }
            Row(label: "Version", value: info.versionName + (info.versionCode.isEmpty ? "" : " (\(info.versionCode))"))
            Row(label: "Size", value: info.sizeText)
            if let installed { Row(label: "On the TV", value: "Installed · version code \(installed.versionCode)", note: "Installing replaces it and keeps its data.") }
            Row(label: "Made for TV", value: info.tvReady ? "Yes" : "No", note: info.tvReady ? nil : "This app has no TV launcher entry. It may not appear on the home screen or work with a remote.")
            Row(label: "Needs Android", value: info.minSdk.map { "API \($0) or newer" } ?? missing)
            Row(label: "Sensitive permissions", value: info.dangerous.isEmpty ? "None" : info.dangerous.joined(separator: ", "))
            HStack {
                Spacer()
                Button(installed == nil ? "Install on TV…" : "Update on TV…") { m.pending = .installAPK(info, url) }.buttonStyle(.borderedProminent).disabled(!m.editable)
            }
        }.card()
    }
}

// MARK: - Launcher

struct LauncherView: View {
    @EnvironmentObject var m: Monitor
    @State var query = ""
    @AppStorage("favouriteApps") var favouritesRaw = ""
    var favourites: [String] { favouritesRaw.split(separator: ",").map(String.init) }
    var body: some View {
        let apps = m.report.apps.filter { $0.launchable && !$0.disabled }
        let shown = apps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.package.localizedCaseInsensitiveContains(query) }
        let favs = favourites.compactMap { f in apps.first { $0.package == f } }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                TextField("Search apps on the TV", text: $query).textFieldStyle(.roundedBorder).onSubmit { if let first = shown.first { m.launch(first) } }
                Text("\(apps.count) apps").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !favs.isEmpty && query.isEmpty {
                        SectionTitle(title: "Favourites", symbol: "star.fill")
                        grid(favs)
                    }
                    SectionTitle(title: query.isEmpty ? "All apps" : "Results")
                    grid(shown)
                    if shown.isEmpty { Empty(title: "No apps match", symbol: "magnifyingglass") }
                }.padding(.bottom, 20)
            }
        }
    }
    func grid(_ list: [AppInfo]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 14)], spacing: 16) {
            ForEach(list) { app in
                Button { m.launch(app) } label: {
                    VStack(spacing: 6) {
                        AppTile(name: app.name, package: app.package, size: 56)
                        Text(app.name).font(.callout).lineLimit(1)
                        if app.running { Text("Running").font(.caption2).foregroundStyle(Tint.good) }
                    }.frame(maxWidth: .infinity).padding(10).surface()
                }
                .buttonStyle(.plain).disabled(!m.online)
                .contextMenu {
                    Button(favourites.contains(app.package) ? "Remove from Favourites" : "Add to Favourites") { toggle(app.package) }
                    Button("Open App Info on TV") { m.openAppInfo(app) }
                }
            }
        }
    }
    func toggle(_ package: String) {
        var list = favourites
        if let i = list.firstIndex(of: package) { list.remove(at: i) } else { list.append(package) }
        favouritesRaw = list.joined(separator: ",")
    }
}

// MARK: - Schedules

struct SchedulesView: View {
    @EnvironmentObject var m: Monitor
    @EnvironmentObject var fleet: Fleet
    @State var action = Schedule.Action.standby
    @State var time = Calendar.current.date(bySettingHour: 23, minute: 30, second: 0, of: Date()) ?? Date()
    @State var days: Set<Int> = Set(1...7)
    var body: some View {
        let mine = fleet.schedules.filter { $0.fingerprint == m.profile }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "New schedule", symbol: "plus.circle")
                    HStack(spacing: 14) {
                        Picker("Action", selection: $action) { ForEach(Schedule.Action.allCases, id: \.self) { Text($0.rawValue) } }.frame(width: 220)
                        DatePicker("At", selection: $time, displayedComponents: .hourAndMinute).frame(width: 140)
                        Spacer()
                    }
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { d in
                            Toggle(Calendar.current.veryShortWeekdaySymbols[d - 1], isOn: Binding(get: { days.contains(d) }, set: { if $0 { days.insert(d) } else { days.remove(d) } }))
                                .toggleStyle(.button)
                        }
                        Spacer()
                        Button("Add Schedule") { add() }.buttonStyle(.borderedProminent).disabled(days.isEmpty || m.profile == nil)
                    }
                    Text("Schedules run while TVScope is open or in the menu bar. They are confirmed now, so they run without asking later; each run is logged in the Health Timeline. Wake needs Remote Start or Wake on LAN on the TV.").font(.caption).foregroundStyle(.secondary)
                }.card()
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "Schedules for \(m.tv?.name ?? "this TV")", symbol: "calendar")
                    if mine.isEmpty { Text("No schedules yet. Try Standby at 23:30 every day, or a weekly Tune-up.").foregroundStyle(.secondary) }
                    ForEach(mine) { s in
                        HStack {
                            Toggle("", isOn: Binding(get: { s.enabled }, set: { v in update(s.id) { $0.enabled = v } })).labelsHidden().toggleStyle(.switch)
                            VStack(alignment: .leading) {
                                Text("\(s.action.rawValue) at \(s.timeText)").fontWeight(.medium)
                                Text(s.daysText + (s.lastRun.map { " · last ran \($0.formatted(.relative(presentation: .named)))" } ?? "")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Run Now") { Task { await m.runScheduled(s.action) } }.disabled(!m.editable && s.action != .wake)
                            Button(role: .destructive) { fleet.schedules.removeAll { $0.id == s.id }; fleet.saveSchedules() } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                        }
                        Divider()
                    }
                }.card()
            }.padding(.bottom, 20)
        }
    }
    func add() {
        guard let profile = m.profile else { return }
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        fleet.schedules.append(Schedule(fingerprint: profile, action: action, hour: c.hour ?? 0, minute: c.minute ?? 0, days: days))
        fleet.saveSchedules()
    }
    func update(_ id: UUID, _ change: (inout Schedule) -> Void) {
        guard let i = fleet.schedules.firstIndex(where: { $0.id == id }) else { return }
        change(&fleet.schedules[i]); fleet.saveSchedules()
    }
}

// MARK: - Health Timeline

struct HealthView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        if let health = m.health { HealthBody(health: health) } else { Empty(title: "Health history starts once the TV is identified", symbol: "waveform.path.ecg") }
    }
}

struct HealthBody: View {
    @EnvironmentObject var m: Monitor
    @ObservedObject var health: HealthStore
    @State var span = 86400.0
    var body: some View {
        let points = downsample(health.points(since: span), to: 480)
        let events = health.events(since: span).reversed()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Picker("", selection: $span) { Text("24 hours").tag(86400.0); Text("7 days").tag(7 * 86400.0) }.pickerStyle(.segmented).frame(width: 220)
                    Spacer()
                    Button("Weekly Report…") { if let url = m.writeWeeklyReport() { NSWorkspace.shared.open(url) } }
                }
                EqualHeightRow {
                    StatTile(title: "Reachable", value: health.uptime(since: span).map { fmt($0, "%", 1) } ?? missing, caption: "While this Mac was watching", symbol: "checkmark.seal")
                    StatTile(title: "Restarts", value: String(health.events(since: span).filter { $0.kind == "restart" }.count), caption: "Android restarts seen", symbol: "arrow.clockwise")
                    StatTile(title: "Crashes", value: String(health.events(since: span).filter { $0.kind == "crash" || $0.kind == "anr" }.count), caption: "App crashes and freezes", symbol: "exclamationmark.triangle")
                    StatTile(title: "Wi-Fi drops", value: String(health.events(since: span).filter { $0.kind == "wifi-drop" }.count), caption: "Disconnections", symbol: "wifi.slash")
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: "CPU and memory", subtitle: "per-minute averages")
                    if points.count < 2 { Text("Collecting… history is recorded once a minute while TVScope runs.").foregroundStyle(.secondary) }
                    else {
                        Chart {
                            ForEach(points) { p in
                                if let v = p.cpu { LineMark(x: .value("Time", p.time), y: .value("%", v), series: .value("Reading", "CPU")).foregroundStyle(Tint.cpu) }
                                if let v = p.memory { LineMark(x: .value("Time", p.time), y: .value("%", v), series: .value("Reading", "Memory")).foregroundStyle(Tint.memory) }
                            }
                            ForEach(Array(health.events(since: span).filter { $0.kind != "action" && $0.kind != "update" })) { e in
                                RuleMark(x: .value("Event", e.time)).foregroundStyle(Tint.warn.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            }
                        }
                        .chartYScale(domain: 0...100).frame(height: 180)
                        HStack { Label("CPU", systemImage: "circle.fill").foregroundStyle(Tint.cpu); Label("Memory", systemImage: "circle.fill").foregroundStyle(Tint.memory); Label("Event", systemImage: "line.diagonal").foregroundStyle(Tint.warn) }.font(.caption).labelStyle(DotLabel())
                    }
                }.card()
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: "Wi-Fi signal", subtitle: "dBm")
                    if points.compactMap(\.wifi).count > 1 {
                        Chart(points.filter { $0.wifi != nil }) { p in LineMark(x: .value("Time", p.time), y: .value("dBm", p.wifi!)).foregroundStyle(Tint.network) }.frame(height: 110)
                    } else { Text("No Wi-Fi readings yet (wired TVs have none).").foregroundStyle(.secondary) }
                }.card()
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: "Events", symbol: "list.bullet")
                    if events.isEmpty { Text("Nothing notable. Restarts, Wi-Fi drops, crashes, low storage, app updates and your actions appear here.").foregroundStyle(.secondary) }
                    ForEach(Array(events.prefix(150))) { e in
                        HStack(spacing: 10) {
                            Image(systemName: e.symbol).frame(width: 20).foregroundStyle(e.kind == "action" || e.kind == "schedule" ? Tint.cpu : e.kind == "update" ? Tint.good : Tint.warn)
                            Text(e.detail).lineLimit(2)
                            Spacer()
                            Text(e.time.formatted(date: span > 86400 ? .abbreviated : .omitted, time: .shortened)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }.card()
            }.padding(.bottom, 20)
        }
    }
}

/// Keeps charts light: at most `count` points, averaging neighbours.
func downsample(_ points: [HealthStore.Point], to count: Int) -> [HealthStore.Point] {
    guard points.count > count, count > 0 else { return points }
    let size = Int((Double(points.count) / Double(count)).rounded(.up))
    return stride(from: 0, to: points.count, by: size).map { start in
        let slice = points[start..<min(start + size, points.count)]
        func avg(_ path: KeyPath<HealthStore.Point, Double?>) -> Double? {
            let v = slice.compactMap { $0[keyPath: path] }
            return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
        }
        return HealthStore.Point(time: slice.first!.time, cpu: avg(\.cpu), memory: avg(\.memory), wifi: avg(\.wifi), temperature: avg(\.temperature), storage: avg(\.storage), online: slice.allSatisfy(\.online))
    }
}

// MARK: - App Updates

struct UpdatesView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        if let health = m.health { UpdatesBody(health: health) } else { Empty(title: "Waiting for the TV", symbol: "arrow.down.app") }
    }
}
struct UpdatesBody: View {
    @EnvironmentObject var m: Monitor
    @ObservedObject var health: HealthStore
    var body: some View {
        let recent = m.report.apps.filter { !$0.versionCode.isEmpty }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("TVScope compares app versions each time it reads the app list (hourly in the background) and lists what changed. Google Play and the TV's firmware install these updates; TVScope only watches.").font(.callout).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: "Updates seen", symbol: "arrow.down.app")
                    if health.updates.isEmpty { Text("No updates seen yet. The first app list is the baseline.").foregroundStyle(.secondary) }
                    ForEach(health.updates.reversed()) { u in
                        HStack {
                            AppTile(name: AppInfo.friendlyName(u.package), package: u.package, size: 30)
                            VStack(alignment: .leading) {
                                Text(AppInfo.friendlyName(u.package)).fontWeight(.medium)
                                Text("Version code \(u.previous) → \(u.version)").font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(u.time.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.card()
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: "Watching", subtitle: "\(recent.count) apps with version information")
                    Button("Open Google Play updates on TV") { Task { await m.send("am start -a android.intent.action.VIEW -d 'market://myapps'", done: "Opened Google Play on the TV.") } }.disabled(!m.online)
                }.card()
            }.padding(.bottom, 20)
        }
    }
}

// MARK: - Tune-up

/// The one-click part of Clean Up.
struct TuneUpCards: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let v = m.values
        let plan = m.report.memoryPlan.filter { $0.verdict == .recommended }
        let cache = m.report.apps.compactMap(\.cacheSize).reduce(0, +)
        let freeable = plan.map(\.kib).reduce(0, +)
        VStack(alignment: .leading, spacing: 16) {
            EqualHeightRow {
                StatTile(title: "Memory available", value: fmt(v["Available MiB"], " MB", 0), caption: "Free plus reclaimable", symbol: "memorychip")
                StatTile(title: "Storage free", value: fmt(v["Storage free"], " GB", 2), caption: "For apps and data", symbol: "internaldrive")
                StatTile(title: "App caches", value: bytes(cache), caption: "Temporary files Android can rebuild", symbol: "trash")
                StatTile(title: "Idle apps", value: "\(plan.count)", caption: fmt(Double(freeable) / 1024, " MB in use", 0), symbol: "moon.zzz")
            }
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "One-click tune-up", symbol: "gauge.with.needle")
                Label("Clears every app's temporary cache. Sign-ins, settings and downloads are kept.", systemImage: "1.circle.fill")
                Label("Stops idle apps that Android marks as cached: " + (plan.isEmpty ? "none right now." : plan.map(\.name).joined(separator: ", ") + "."), systemImage: "2.circle.fill")
                Label("Measures memory and storage before and after, and shows the difference.", systemImage: "3.circle.fill")
                HStack {
                    Button("Only clear app caches…") { m.pending = .trimCaches }.disabled(!m.editable)
                    Spacer()
                    Button("Run Tune-up…") { m.pending = .tuneUp(plan) }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!m.editable)
                }
                Text("Android restarts stopped apps when you open them, and may refill memory over time; that is normal. Tune-up never clears app data or uninstalls anything.").font(.caption).foregroundStyle(.secondary)
            }.card()
        }
    }
}

// MARK: - Screen Capture

struct CaptureView: View {
    @EnvironmentObject var m: Monitor
    @State var image: NSImage?
    @State var working = false
    @State var seconds = 15
    @State var video: URL?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Button { Task { working = true; image = await m.screenshot(); working = false } } label: { Label("Take Screenshot", systemImage: "camera") }.buttonStyle(.borderedProminent)
                    Divider().frame(height: 20)
                    Picker("Record", selection: $seconds) { ForEach([5, 15, 30, 60, 180], id: \.self) { Text("\($0) s").tag($0) } }.frame(width: 150)
                    Button { Task { working = true; video = await m.record(seconds: seconds); working = false } } label: { Label("Record Screen", systemImage: "record.circle") }
                    if working { ProgressView().controlSize(.small) }
                    Spacer()
                }.disabled(!m.online || working)
                Text("Protected video (Netflix, Prime Video, live TV with copy protection) shows as black. Recordings are stored on the TV only while they are copied, then deleted from it.").font(.caption).foregroundStyle(.secondary)
                if image == nil && video == nil {
                    Empty(title: "No captures yet", symbol: "camera.viewfinder", detail: "Screenshots and recordings from the TV appear here, ready to copy or save.").surface()
                }
                if let image {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
                        HStack {
                            Text("\(Int(image.size.width)) × \(Int(image.size.height))").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([image]) }
                            Button("Save…") { save(image) }
                        }
                    }.card()
                }
                if let video {
                    HStack {
                        Label(video.lastPathComponent, systemImage: "film")
                        Spacer()
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([video]) }
                        Button("Save…") { saveVideo(video) }
                    }.card()
                }
            }.padding(.bottom, 20)
        }
    }
    func save(_ image: NSImage) {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "TV Screenshot \(Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: ".")).png"
        guard panel.runModal() == .OK, let url = panel.url, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
    func saveVideo(_ file: URL) {
        let panel = NSSavePanel(); panel.nameFieldStringValue = file.lastPathComponent
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.copyItem(at: file, to: url)
    }
}
