import Foundation

/// Carries saved data over from before the app was renamed. These are the only places the old name is still needed.
enum OldName {
    static let bundleID = "local.mehedee.TVMonitor"
    static let folder = "TV-Monitor"
    static let keychainService = "TV-Monitor Google TV Remote"

    /// First launch under the new app ID: copies settings without replacing newer ones. The old settings stay, so the previous version still opens.
    static func copySettings(from old: [String: Any]?, to defaults: UserDefaults) {
        guard let old, !defaults.bool(forKey: "copiedOldSettings") else { return }
        // macOS asks for notification permission per app ID, so the new ID must ask again.
        for (key, value) in old where key != "notificationsAsked" && defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
        defaults.set(true, forKey: "copiedOldSettings")
    }
}
