import SwiftUI

struct AppsView: View {
    @EnvironmentObject var m: Monitor
    @State var query = ""
    @State var sort = "Name"
    @State var selected: String?
    var apps: [AppInfo] {
        m.report.apps.filter { a in
            guard query.isEmpty || a.name.localizedCaseInsensitiveContains(query) || a.package.localizedCaseInsensitiveContains(query) else { return false }
            switch m.appFilter {
            case "Installed": return !a.system
            case "TV apps": return a.launchable
            case "Running": return a.running
            case "System": return a.system && a.installedForUser && !a.disabled
            case "Disabled": return a.disabled || !a.installedForUser
            default: return true
            }
        }.sorted { a, b in
            switch sort {
            case "Memory": a.memoryKiB > b.memoryKiB
            case "Storage": (a.appSize ?? 0) + (a.dataSize ?? 0) > (b.appSize ?? 0) + (b.dataSize ?? 0)
            case "Screen time": (a.screenTime ?? 0) > (b.screenTime ?? 0)
            case "Cache": (a.cacheSize ?? 0) > (b.cacheSize ?? 0)
            default: a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Show", selection: $m.appFilter) {
                    ForEach(["Installed", "TV apps", "Running", "System", "Disabled", "All"], id: \.self) { name in
                        Text(name == "Disabled" ? "Disabled (\(m.report.apps.filter { $0.disabled || !$0.installedForUser }.count))" : name)
                    }
                }.fixedSize()
                Spacer()
                TextField("Search apps", text: $query).textFieldStyle(.roundedBorder).frame(minWidth: 120, maxWidth: 220)
                Picker("Sort by", selection: $sort) { ForEach(["Name", "Screen time", "Memory", "Storage", "Cache"], id: \.self) { Text($0) } }.fixedSize()
            }
            if m.appFilter == "Disabled" {
                Text("Apps switched off by firmware, a setup step or you. Enabling restores the app's interface on the TV; streaming services can still refuse playback outside their region.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            content
        }
        .onAppear { if selected == nil { selected = apps.first?.package } }
        .onChange(of: m.appFilter) { if !apps.contains(where: { $0.package == selected }) { selected = apps.first?.package } }
    }
    private func caption(_ app: AppInfo) -> String {
        if m.appFilter == "Disabled" { return app.disabledReason ?? app.status }
        if sort == "Screen time" { return app.screenTime.map(screenTime) ?? "Not used" }
        return app.package
    }
    var content: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                List(apps, selection: $selected) { app in
                    HStack(spacing: 12) {
                        AppTile(name: app.name, package: app.package, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).fontWeight(.medium).lineLimit(1)
                            Text(caption(app)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if app.running { Pill(text: bytes(Double(app.memoryKiB) * 1024), color: Tint.good) }
                        if app.disabled { Pill(text: "Disabled", color: Tint.warn) }
                        if !app.installedForUser { Pill(text: "Removed", color: .secondary) }
                    }.padding(.vertical, 3).tag(app.package)
                }
                .listStyle(.inset).scrollContentBackground(.hidden)
                .surface()
                .overlay { if apps.isEmpty { Empty(title: m.appFilter == "Disabled" && query.isEmpty ? "No disabled apps" : "No matching apps", symbol: "app.dashed") } }
                Text("\(apps.count) apps · inventory from \(m.report.inventoryTime?.formatted(date: .omitted, time: .shortened) ?? "—")").font(.caption).foregroundStyle(.secondary)
            }.frame(minWidth: 210, maxWidth: 400)
            if let app = m.report.apps.first(where: { $0.package == selected }) { AppDetail(app: app).id(app.package) }
            else { Empty(title: "Select an app", symbol: "hand.point.left", detail: "See its memory, storage and status, and manage it.").frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
    }
}

struct AppDetail: View {
    @EnvironmentObject var m: Monitor
    @AppStorage("controlLevel") var levelRaw = ControlLevel.standard.rawValue
    let app: AppInfo
    var level: ControlLevel { ControlLevel(rawValue: levelRaw) ?? .standard }
    var protected: Bool { hardProtected.contains(app.package) || app.package == m.report.home || app.package == m.report["ime"].clean }
    /// Standard: only your own apps. Advanced: stop/clear cache for system apps. Expert: disable and clear data too.
    func allowed(_ action: AppAction) -> Bool {
        if protected { return false }
        switch action {
        case .enable, .restore: return true
        case .redisable: return true
        case .forceStop: return !app.system || level != .standard
        case .clearData, .disable: return !app.system || level == .expert
        }
    }
    var body: some View {
        let detail = m.appDetail[app.package] ?? ""
        let plan = m.report.memoryPlan.first { $0.package == app.package }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                FitStack(alignment: .center) {
                    HStack(spacing: 16) {
                        AppTile(name: app.name, package: app.package, size: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.name).font(.title2.bold())
                            Text(app.package).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        Spacer(minLength: 0)
                    }
                    if app.launchable && !app.disabled { Button { m.launch(app) } label: { Label("Open on TV", systemImage: "play.fill") }.buttonStyle(.borderedProminent).controlSize(.large) }
                }
                HStack {
                    Pill(text: app.status, color: app.disabled ? Tint.warn : app.running ? Tint.good : .secondary)
                    Pill(text: app.category)
                    Pill(text: app.source, color: .secondary, symbol: "arrow.down.app")
                }
                }.card()
                if app.disabled || !app.installedForUser {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(title: "Disabled app", symbol: "nosign")
                        Text(app.disabledReason ?? "Not installed for the TV's main user.").fontWeight(.medium)
                        Text(explainDisable).font(.callout).foregroundStyle(.secondary)
                        HStack {
                            if !app.installedForUser { Button("Restore for this user…") { m.pending = .app(.restore, app) }.buttonStyle(.borderedProminent) }
                            else if app.systemLocked { Button("Open App info on TV") { m.openAppInfo(app, choose: "Enable") }.buttonStyle(.borderedProminent) }
                            else { Button("Enable app…") { m.pending = .app(.enable, app) }.buttonStyle(.borderedProminent) }
                        }.disabled(!m.editable)
                        if app.systemLocked { Text("Android doesn't let TVScope enable an app that a system app turned off. Open its App info and choose Enable there with the remote, if the TV offers it.").font(.callout) }
                        Text("Enabling can't unlock content that a streaming service restricts by region or subscription.").font(.caption).foregroundStyle(.secondary)
                    }.card()
                } else if m.actions?.appNote(app.package) == "enabled-by-user" {
                    HStack {
                        Label("You enabled this app with TVScope.", systemImage: "checkmark.seal.fill").foregroundStyle(Tint.good)
                        Spacer()
                        Button("Disable again…") { m.pending = .app(.redisable, app) }.disabled(!m.editable)
                    }.card()
                }
                FitStack {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionTitle(title: "Storage")
                        Row(label: "App", value: bytes(app.appSize))
                        Row(label: "Data", value: bytes(app.dataSize), note: "Sign-ins, settings, downloads")
                        Row(label: "Cache", value: bytes(app.cacheSize), note: "Temporary; safe to clear")
                    }.card().frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 4) {
                        SectionTitle(title: "Activity")
                        Row(label: "Screen time", value: app.screenTime.map(screenTime) ?? "Not used", note: m.report.screenTimeSince.map { "Since " + when($0) })
                        Row(label: "Memory", value: app.running ? bytes(Double(app.memoryKiB) * 1024) : "Not running")
                        Row(label: "CPU", value: app.running ? fmt(app.cpu, "%", 0) : "—")
                        Row(label: "Memory status", value: plan?.reason ?? "—")
                    }.card().frame(maxWidth: .infinity)
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "Manage")
                    if protected { Label("This is a core part of the TV. TVScope won't stop, clear or disable it.", systemImage: "lock.shield").foregroundStyle(.secondary) }
                    manage("Clear cache", "trash", "Opens this app's App info on the TV; select Clear cache there. This firmware has no cache-only command over ADB.", enabled: app.installedForUser) { m.openAppInfo(app) }
                    manage("Force stop", "stop.circle", "Closes the app and its background work now.", enabled: allowed(.forceStop) && app.running) { m.pending = .app(.forceStop, app) }
                    if let plan, plan.verdict != .protected { manage("Free its memory", "wand.and.sparkles", "Stops only idle background processes. " + plan.reason + ".", enabled: true) { m.pending = .freeMemory([plan]) } }
                    manage("Clear data", "exclamationmark.triangle", "Deletes all of the app's data, including sign-ins. Cannot be undone.", enabled: allowed(.clearData) && !app.disabled, destructive: true) { m.pending = .app(.clearData, app) }
                    if !app.disabled { manage("Disable", "nosign", "Hides and stops the app until you enable it again.", enabled: allowed(.disable), destructive: true) { m.pending = .app(.disable, app) } }
                    if !protected && level != .expert && app.system { Text("System apps: switch to \(level == .standard ? "Advanced or Expert" : "Expert") in Preferences for more actions.").font(.caption).foregroundStyle(.secondary) }
                }.card().disabled(!m.editable)
                if !detail.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionTitle(title: "Details")
                        let lines = detail.lines
                        Row(label: "Version", value: lines.first { $0.hasPrefix("versionName=") }.map { String($0.dropFirst(12)) } ?? app.versionCode)
                        Row(label: "Installed", value: lines.first { $0.hasPrefix("firstInstallTime=") }.map { String($0.dropFirst(17)) } ?? missing)
                        Row(label: "Updated", value: lines.first { $0.hasPrefix("lastUpdateTime=") }.map { String($0.dropFirst(15)) } ?? missing)
                        Row(label: "Permissions granted", value: lines.last.flatMap { Int($0) }.map(String.init) ?? missing)
                        TechnicalDetails(pairs: [("Package", app.package), ("Version code", app.versionCode), ("Installer", app.installer)] + lines.filter { $0.contains("=") }.map { l in let p = l.split(separator: "=", maxSplits: 1); return (String(p[0]), p.count > 1 ? String(p[1]) : "") })
                    }.card()
                }
            }.padding(.bottom, 20)
        }
        .onAppear { m.loadDetail(app) }
    }
    var explainDisable: String {
        switch app.disabledBy?.clean {
        case "com.sony.dtv.sonyselect": "Sony Select turns off partner apps that aren't offered in your TV's region or country setting."
        case "com.google.android.partnersetup": "Google's partner setup turned this off, usually because Google TV replaced it."
        case "com.sony.dtv.preinappfiltering", "com.sony.dtv.preinstalledappfiltering": "Sony filters preinstalled apps by the country chosen during TV setup."
        default: !app.installedForUser ? "The app is on the TV but not installed for the main user. Restoring reuses the preinstalled copy." : "The firmware ships this app switched off."
        }
    }
    func manage(_ title: String, _ symbol: String, _ detail: String, enabled: Bool, destructive: Bool = false, run: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(destructive ? Tint.bad : Tint.cpu)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(title + (destructive ? "…" : ""), role: destructive ? .destructive : nil, action: run).disabled(!enabled)
        }
    }
}

struct CleanUpView: View {
    @EnvironmentObject var m: Monitor
    @AppStorage("controlLevel") var levelRaw = ControlLevel.standard.rawValue
    @AppStorage("memoryExclusions") var exclusions = ""
    @State var selection = Set<String>()
    @State var initialized = false
    var excluded: Set<String> { Set(exclusions.split(separator: ",").map(String.init)) }
    var body: some View {
        let plan = m.report.memoryPlan
        let v = m.values
        let recommended = plan.filter { $0.verdict == .recommended && !excluded.contains($0.package) }
        let reviewAllowed = (ControlLevel(rawValue: levelRaw) ?? .standard) != .standard
        let chosen = plan.filter { selection.contains($0.package) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TuneUpCards()
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(recommended.isEmpty ? "Nothing needs freeing" : "\(recommended.count) idle app\(recommended.count == 1 ? "" : "s") can be cleared").font(.title2.bold())
                        Text(recommended.isEmpty ? "Your apps are either in use or already managed by Android. Android also frees idle apps by itself when memory runs low." : "About \(bytes(Double(recommended.map(\.kib).reduce(0, +)) * 1024)) is held by apps you aren't using.").foregroundStyle(.secondary)
                        HStack {
                            Button("Free selected (\(chosen.count))") { m.pending = .freeMemory(chosen) }.buttonStyle(.borderedProminent).controlSize(.large).disabled(chosen.isEmpty || !m.editable)
                            Button("Select recommended") { selection = Set(recommended.map(\.package)) }.disabled(recommended.isEmpty)
                            Button("Clear selection") { selection = [] }.disabled(selection.isEmpty)
                        }
                    }
                    Spacer()
                }.card()
                ForEach(Verdict.allCases, id: \.self) { verdict in
                    let items = plan.filter { $0.verdict == verdict }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Circle().fill(color(verdict)).frame(width: 10, height: 10)
                                SectionTitle(title: verdict.rawValue, subtitle: "\(items.count) · " + bytes(Double(items.map(\.kib).reduce(0, +)) * 1024))
                            }
                            Text(explain(verdict, reviewAllowed)).font(.caption).foregroundStyle(.secondary)
                            ForEach(items) { c in
                                let selectable = verdict == .recommended || (verdict == .review && reviewAllowed)
                                HStack(spacing: 12) {
                                    if verdict != .protected {
                                        Toggle("", isOn: Binding(get: { selection.contains(c.package) }, set: { on in if on { selection.insert(c.package) } else { selection.remove(c.package) } }))
                                            .toggleStyle(.checkbox).labelsHidden().disabled(!selectable)
                                    }
                                    AppTile(name: c.name, package: c.package, size: 28)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(c.name).fontWeight(.medium)
                                        Text(c.reason).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if excluded.contains(c.package) { Pill(text: "Excluded", color: .secondary) }
                                    Text(bytes(Double(c.kib) * 1024)).monospacedDigit().foregroundStyle(.secondary)
                                    if verdict != .protected {
                                        Menu { Button(excluded.contains(c.package) ? "Include in suggestions" : "Never suggest") { toggleExclusion(c.package) } } label: { Image(systemName: "ellipsis.circle") }
                                            .menuStyle(.borderlessButton).frame(width: 30)
                                    }
                                }.opacity(verdict == .protected ? 0.75 : 1)
                            }
                        }.card()
                    }
                }
                if plan.isEmpty { Empty(title: "Reading memory…", symbol: "memorychip", detail: "The per-app memory reading arrives with the next detailed sample (up to 15 seconds).") }
            }.padding(.bottom, 20)
        }
        .onAppear { if !recommended.isEmpty && !initialized { selection = Set(recommended.map(\.package)); initialized = true } }
        .onChange(of: plan.map(\.package)) { _, _ in
            selection = selection.intersection(Set(plan.filter { $0.verdict != .protected }.map(\.package)))
            if !initialized && !recommended.isEmpty { selection = Set(recommended.map(\.package)); initialized = true }
        }
    }
    func toggleExclusion(_ p: String) {
        var set = excluded
        if set.contains(p) { set.remove(p) } else { set.insert(p); selection.remove(p) }
        exclusions = set.sorted().joined(separator: ",")
    }
    func color(_ v: Verdict) -> Color { v == .recommended ? Tint.good : v == .review ? Tint.warn : .secondary }
    func explain(_ v: Verdict, _ reviewAllowed: Bool) -> String {
        switch v {
        case .recommended: "Idle TV apps you aren't using. Safe to clear; they reopen normally, just a little slower the first time."
        case .review: reviewAllowed ? "Idle system or recent apps. Safe, but Android may restart them, so the gain can be short-lived." : "Idle system or recent apps. Switch to Advanced in Preferences to select them."
        case .protected: "In use, playing, on screen or part of the TV's core. TVScope never stops these."
        }
    }
}
