import Foundation

/// One installed (or installable-for-user) package, assembled from the inventory batch.
struct AppInfo: Identifiable, Hashable {
    var id: String { package }
    let package: String
    var versionCode = ""
    var installer = ""
    var system = false
    var disabled = false
    var installedForUser = true
    var launchable = false
    var disabledBy: String?
    /// Turned off by a system app (Android state 2). Android then refuses to enable it over ADB; only the TV's own settings can.
    var systemLocked = false
    var appSize: Double?
    var dataSize: Double?
    var cacheSize: Double?
    var screenTime: Double?
    var running = false
    var memoryKiB = 0
    var cpu = 0.0

    var name: String { AppInfo.friendlyName(package) }
    var category: String { !system ? "Your app" : vendor.map { "\($0) app" } ?? "System app" }
    var kind: String { !installedForUser ? "Removed for user" : disabled ? "Disabled" : system ? (vendor ?? "System") : "Installed" }
    /// TV maker that ships this system package, when recognisable.
    var vendor: String? { AppInfo.vendors.first { package.hasPrefix($0.0) }?.1 }
    static let vendors = [("com.sony.", "Sony"), ("com.hisense.", "Hisense"), ("com.jamdeo.", "Hisense"), ("com.tcl.", "TCL"), ("com.haier.", "Haier"),
                          ("com.xiaomi.", "Xiaomi"), ("com.mitv.", "Xiaomi"), ("com.philips.", "Philips"), ("com.tpvision.", "Philips"),
                          ("com.nvidia.", "NVIDIA"), ("com.amazon.tv.", "Amazon"), ("com.sharp.", "Sharp"), ("com.skyworth.", "Skyworth"), ("com.changhong.", "Changhong")]
    var source: String {
        switch installer {
        case "com.android.vending": "Google Play"
        case "", "null": system ? "Preinstalled" : "Sideloaded"
        default: installer
        }
    }
    var status: String { !installedForUser ? "Not installed for this user" : disabled ? "Disabled" : running ? "Running" : "Not running" }
    var disabledReason: String? {
        guard disabled, let by = disabledBy?.clean, !by.isEmpty else { return disabled ? "Disabled by firmware default" : nil }
        return "Disabled by " + AppInfo.friendlyName(by)
    }
    var monogram: String { String(name.prefix(1)).uppercased() }

    static let names: [String: String] = [
        "com.netflix.ninja": "Netflix", "com.google.android.youtube.tv": "YouTube", "com.amazon.amazonvideo.livingroom": "Prime Video",
        "com.disney.disneyplus": "Disney+", "com.spotify.tv.android": "Spotify", "com.apple.atve.sony.appletv": "Apple TV",
        "com.sonypicturescore": "Sony Pictures Core", "com.google.android.videos": "Google TV (Play Movies)",
        "com.sony.dtv.kenhchonloc": "Kênh Chọn Lọc", "com.sony.dtv.b2b.softap": "Sony B2B SoftAP", "com.viewlift.hoichoi": "hoichoi",
        "com.bongo.bongobdandroidtv": "Bongo", "com.soundcloud.android": "SoundCloud", "com.sony.dtv.sonyselect": "Sony Select",
        "com.google.android.partnersetup": "Google Partner Setup", "com.sony.dtv.preinstalledappfiltering": "Sony Preinstalled App Filtering",
        "com.google.android.apps.tv.launcherx": "Google TV Home", "com.android.tv.settings": "TV Settings", "com.sony.dtv.tvx": "Sony TV (Live TV)",
        "com.google.android.katniss": "Google Assistant", "com.google.android.gms": "Google Play Services", "com.android.vending": "Google Play Store",
        "com.google.android.tvrecommendations": "Recommendations", "com.google.android.inputmethod.latin": "Gboard",
        "com.sony.dtv.notificationcenter": "Notification Center", "com.sony.dtv.systemupdate": "System Update", "com.android.systemui": "System UI",
        "com.google.android.tungsten.setupwraith": "Google TV Setup", "com.sony.dtv.remotestart": "Remote Start", "com.sony.dtv.ipcontrol": "IP Control",
        "com.google.android.tv.remote.service": "Google TV Remote Service", "com.sony.dtv.braviasyncmenu": "BRAVIA Sync Menu",
        "com.sony.dtv.photosharingplus": "Photo Sharing Plus", "com.sony.dtv.helpguidecontents": "Help Guide", "tv.samba.ssm": "Samba TV",
        "com.google.android.youtube.tvmusic": "YouTube Music", "com.google.android.youtube.tvkids": "YouTube Kids", "com.plexapp.android": "Plex",
        "org.videolan.vlc": "VLC", "com.hbo.hbonow": "Max", "com.amazon.avod.thirdpartyclient": "Prime Video", "com.sony.dtv.seeds.iot": "Sony IoT Services",
        "com.sony.dtv.airplayapp": "AirPlay", "com.sony.dtv.audiooutput": "Sony Audio Output", "com.mediatek.agent": "MediaTek Agent",
        "com.mediatek.dmagent": "MediaTek Device Agent", "com.dolby.android.audio.service": "Dolby Audio", "com.google.android.apps.mediashell": "Chromecast built-in",
        "com.sony.dtv.connecteddevicesettings": "Sony Connected Devices", "com.google.process.gservices": "Google Services", "com.android.providers.tv": "TV Channels Provider",
    ]
    static func friendlyName(_ package: String) -> String {
        if let known = names[package] { return known }
        let skip: Set<String> = ["com", "org", "tv", "android", "app", "apps", "dtv", "sony", "google", "mediatek", "net", "co", "atv", "androidtv", "leanback", "mobile"]
        let words = package.split(separator: ".").map(String.init).filter { !skip.contains($0.lowercased()) }
        let pick = words.suffix(2).joined(separator: " ")
        guard !pick.isEmpty else { return package }
        let title = pick.replacingOccurrences(of: "_", with: " ").split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        // One generic word reads better with its maker: "Sony Gestureapp", "MediaTek Agent".
        let vendor = [("com.sony.", "Sony"), ("com.mediatek.", "MediaTek"), ("com.google.", "Google"), ("com.android.", "Android")].first { package.hasPrefix($0.0) }?.1
        return words.count == 1 && vendor != nil ? vendor! + " " + title : title
    }
}

extension Report {
    func computeApps() -> [AppInfo] {
        let disabled = Set(self["disabled"].lines.map { $0.replacingOccurrences(of: "package:", with: "") })
        let system = Set(self["system"].lines.map { $0.replacingOccurrences(of: "package:", with: "") })
        let launch = Set(self["launch"].lines)
        var reasons = [String: String](), locked = Set<String>()
        for line in self["reason"].lines {
            let w = line.words
            if w.count >= 2, !w[1].hasPrefix("enabled=") { reasons[w[0]] = w[1] }
            if w.count >= 2, w.last == "enabled=2" { locked.insert(w[0]) }
        }
        var sizes = [String: (Double?, Double?, Double?)]()
        func array(_ prefix: String) -> [String] {
            guard let line = self["sizes"].lines.first(where: { $0.hasPrefix(prefix + ": ") }) else { return [] }
            let body = line.dropFirst(prefix.count + 2).trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            return body.components(separatedBy: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }
        }
        let names = array("Package Names"), app = array("App Sizes"), data = array("App Data Sizes"), cache = array("Cache Sizes")
        if names.count == app.count, names.count == data.count, names.count == cache.count {
            for (i, name) in names.enumerated() { sizes[name] = (Double(app[i]), Double(data[i]), Double(cache[i])) }
        }
        var usage = [String: (Int, Double, Bool)]()
        for row in processes where row.uid >= 10000 && row.name.packagePart.isPackage {
            var entry = usage[row.name.packagePart] ?? (0, 0, false)
            entry.0 += row.pss ?? 0; entry.1 += row.cpu ?? 0; entry.2 = true
            usage[row.name.packagePart] = entry
        }
        var result = [String: AppInfo]()
        for line in self["packages"].lines {
            let w = line.words
            guard let first = w.first, first.hasPrefix("package:") else { continue }
            var info = AppInfo(package: String(first.dropFirst(8)))
            info.versionCode = w.first(where: { $0.hasPrefix("versionCode:") }).map { String($0.dropFirst(12)) } ?? ""
            info.installer = w.first(where: { $0.hasPrefix("installer=") }).map { String($0.dropFirst(10)) } ?? ""
            result[info.package] = info
        }
        for line in self["all"].lines where line.hasPrefix("package:") {
            let name = String(line.dropFirst(8))
            if result[name] == nil { var info = AppInfo(package: name); info.installedForUser = false; result[name] = info }
        }
        for (name, var info) in result {
            info.system = system.contains(name) || !info.installedForUser
            info.disabled = disabled.contains(name)
            info.launchable = launch.contains(name)
            info.disabledBy = reasons[name]
            info.screenTime = screenTime[name]
            info.systemLocked = info.disabled && locked.contains(name)
            if let s = sizes[name] { info.appSize = s.0; info.dataSize = s.1; info.cacheSize = s.2 }
            if let u = usage[name] { info.memoryKiB = u.0; info.cpu = u.1; info.running = u.2 }
            result[name] = info
        }
        return result.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

// MARK: - Clean Up

enum Verdict: String, CaseIterable { case recommended = "Recommended", review = "Review", protected = "Protected" }

struct MemoryCandidate: Identifiable {
    var id: String { package }
    let package: String
    let kib: Int
    let verdict: Verdict
    let reason: String
    var name: String { AppInfo.friendlyName(package) }
}

extension Report {
    /// Groups app processes by package and classifies them using Android's own OOM class.
    /// Recommended: cached user apps. Review: other cached apps, or the previous app. Everything else is protected.
    func computeMemoryPlan() -> [MemoryCandidate] {
        var byPackage = [String: [TaskRow]]()
        for row in processes where row.uid >= 10000 && row.pss != nil && row.name.packagePart.isPackage {
            byPackage[row.name.packagePart, default: []].append(row)
        }
        let ime = self["ime"].clean
        let launchable = Set(self["launch"].lines)
        return byPackage.map { package, rows in
            let kib = rows.compactMap(\.pss).reduce(0, +)
            let groups = Set(rows.compactMap(\.group))
            let userApp = users[package] != nil
            let core = Self.corePrefixes.contains(where: package.hasPrefix)
            func make(_ v: Verdict, _ why: String) -> MemoryCandidate { MemoryCandidate(package: package, kib: kib, verdict: v, reason: why) }
            if package == foreground { return make(.protected, "On screen now") }
            if active.contains(package) { return make(.protected, "Playing media") }
            if package == home { return make(.protected, "TV home screen") }
            if package == ime { return make(.protected, "On-screen keyboard") }
            if ["com.android.systemui", "com.google.android.gms", "android"].contains(package) { return make(.protected, "Core Android service") }
            let busy = groups.subtracting(["Cached", "Previous"])
            if !busy.isEmpty {
                let g = busy.sorted().first ?? ""
                let why = g.contains("Service") ? "Running a background service" : g.contains("Persistent") ? "Always-on system component" : g == "Perceptible" ? "Doing something you can notice" : g == "Visible" || g == "Foreground" ? "Visible or in use" : "In use by Android (\(g))"
                return make(.protected, why)
            }
            if groups.isEmpty { return make(.protected, "Memory class not reported") }
            if groups.contains("Previous") { return make(.review, "The last app you used; kept for quick switching") }
            // Idle TV apps (yours or preinstalled, like Prime Video) are safe; idle internal components tend to restart.
            if userApp || !core || launchable.contains(package) { return make(.recommended, "Idle in the background (cached)") }
            return make(.review, "Idle system component; Android may restart it")
        }.sorted { ($0.verdict == $1.verdict) ? $0.kib > $1.kib : Verdict.allCases.firstIndex(of: $0.verdict)! < Verdict.allCases.firstIndex(of: $1.verdict)! }
    }
}
