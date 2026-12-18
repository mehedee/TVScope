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
    /// Trim caches, then free the given idle apps; reports measured before/after.
    case tuneUp([MemoryCandidate])
    /// (option, current value on TV, value from backup)
    case restoreSettings([(Option, String, String)])
    case installAPK(APKInfo, URL)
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
        case let .tuneUp(list): return (["pm trim-caches 999G"] + list.map { "am kill --user 0 \($0.package)" }).joined(separator: "; ")
        case let .restoreSettings(list): return list.map { "settings put \($0.0.namespace) \($0.0.rawValue) \($0.2)" }.joined(separator: "; ")
        case let .installAPK(apk, _): return "adb install -r \(apk.package)"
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
        case .tuneUp: return "Run Tune-up?"
        case let .restoreSettings(list): return "Restore \(list.count) setting\(list.count == 1 ? "" : "s") from backup?"
        case let .installAPK(apk, _): return "Install \(apk.label) \(apk.versionName)?"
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
        case let .tuneUp(list): return "1. Clear temporary cached files of every app (sign-ins and settings are kept).\n2. Stop idle background apps: " + (list.isEmpty ? "none suggested." : list.map(\.name).joined(separator: ", ") + ".") + "\nMeasured before/after results are shown afterwards."
        case let .restoreSettings(list): return list.map { "\($0.0.title): \($0.0.label($0.1)) → \($0.0.label($0.2))" }.joined(separator: "\n") + "\n\nEach value is read back after it is written; originals are saved for restore."
        case let .installAPK(apk, _): return "Package \(apk.package) · \(bytes(Double(apk.size)))\n" + (apk.dangerous.isEmpty ? "No sensitive permissions requested." : "Sensitive permissions: " + apk.dangerous.joined(separator: ", ")) + "\n\nOnly install apps from sources you trust."
        }
    }
    var destructive: Bool {
        switch self {
        case .app(.enable, _), .app(.restore, _), .setting, .restoreSettings: false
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
        case let .restoreSettings(list):
            var done = [String]()
            for (option, old, new) in list {
                do { _ = try await perform(.setting(option, old, new, false), shell: shell); done.append(option.title) }
                catch { return "Restored \(done.count) of \(list.count). Stopped at \(option.title): \(error.localizedDescription)" }
            }
            return "Restored \(done.count) setting\(done.count == 1 ? "" : "s") and verified each value."
        case let .tuneUp(list):
            var fresh = Report()
            try await fresh.ingest(shell(Bridge.fast))
            let ram = fresh.sample.values["Available MiB"], disk = fresh.sample.values["Storage free"]
            _ = try await shell("pm trim-caches 999G")
            var freed = "No idle apps to stop."
            if !list.isEmpty { freed = (try? await perform(.freeMemory(list), shell: shell)) ?? "Idle apps were active again; none stopped." }
            try await Task.sleep(for: .seconds(2))
            try await fresh.ingest(shell(Bridge.fast + "\n" + "echo @disk; df -k /data | tail -1"))
            return "Tune-up done · available memory \(fmt(ram, " MiB", 0)) → \(fmt(fresh.sample.values["Available MiB"], " MiB", 0)) · free storage \(fmt(disk, " GB", 2)) → \(fmt(fresh.sample.values["Storage free"], " GB", 2)). " + (list.isEmpty ? "" : freed.components(separatedBy: " · ").first ?? "")
        case .installAPK:
            throw Failure("Installs run through the Apps page.")
        case .trimCaches:
            let before = try await shell("dumpsys diskstats | grep '^App Cache Size'").words.last.flatMap(Double.init)
            _ = try await shell(change.command)
            return "Cached files cleared. Android reported \(bytes(before)) of cache before clearing; sizes refresh in a few minutes."
        }
    }
}
