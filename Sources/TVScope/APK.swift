import Foundation

/// What an APK declares, read from its binary AndroidManifest.xml before installing.
struct APKInfo: Equatable {
    var package = ""
    var label = ""
    var versionName = ""
    var versionCode = ""
    var minSdk: Int?
    var targetSdk: Int?
    var size: Int64 = 0
    var permissions = [String]()
    var tvReady = false

    static let sensitive: Set<String> = [
        "CAMERA", "RECORD_AUDIO", "READ_CONTACTS", "WRITE_CONTACTS", "GET_ACCOUNTS", "ACCESS_FINE_LOCATION", "ACCESS_COARSE_LOCATION",
        "ACCESS_BACKGROUND_LOCATION", "READ_EXTERNAL_STORAGE", "WRITE_EXTERNAL_STORAGE", "MANAGE_EXTERNAL_STORAGE", "READ_MEDIA_IMAGES",
        "READ_MEDIA_VIDEO", "READ_MEDIA_AUDIO", "READ_PHONE_STATE", "CALL_PHONE", "READ_SMS", "SEND_SMS", "RECEIVE_SMS", "BODY_SENSORS",
        "READ_CALENDAR", "WRITE_CALENDAR", "REQUEST_INSTALL_PACKAGES", "SYSTEM_ALERT_WINDOW", "BIND_ACCESSIBILITY_SERVICE",
        "WRITE_SETTINGS", "QUERY_ALL_PACKAGES", "PACKAGE_USAGE_STATS", "BIND_DEVICE_ADMIN", "INSTALL_PACKAGES", "WRITE_SECURE_SETTINGS"]
    /// Permissions worth a second look, shown by their short names.
    var dangerous: [String] {
        Set(permissions.map { $0.components(separatedBy: ".").last ?? $0 }.filter { Self.sensitive.contains($0) }).sorted()
    }
    var sizeText: String { bytes(Double(size)) }
}

enum APKReader {
    /// Reads the manifest with the system `unzip`, then parses Android's binary XML.
    static func read(_ url: URL) throws -> APKInfo {
        guard url.pathExtension.lowercased() == "apk" else { throw Failure("Choose an .apk file.") }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-p", url.path, "AndroidManifest.xml"]
        p.standardOutput = out; p.standardError = Pipe()
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0, !data.isEmpty else { throw Failure("This file isn't a valid APK (no manifest). Split APK bundles (.apks, .xapk) aren't supported.") }
        var info = try parse(data)
        info.size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        if info.label.isEmpty { info.label = url.deletingPathExtension().lastPathComponent }
        return info
    }

    // Android attribute resource ids, used when obfuscated APKs strip attribute names.
    static let ids: [UInt32: String] = [0x0101_021b: "versionCode", 0x0101_021c: "versionName", 0x0101_0001: "label",
                                        0x0101_0003: "name", 0x0101_020c: "minSdkVersion", 0x0101_0270: "targetSdkVersion"]

    static func parse(_ data: Data) throws -> APKInfo {
        let bytes = [UInt8](data)
        func u16(_ o: Int) -> Int { o + 1 < bytes.count ? Int(bytes[o]) | Int(bytes[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> UInt32 { o + 3 < bytes.count ? UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 | UInt32(bytes[o + 2]) << 16 | UInt32(bytes[o + 3]) << 24 : 0 }
        guard bytes.count > 8, u16(0) == 0x0003 else { throw Failure("The APK's manifest isn't in Android's binary format.") }

        var strings = [String](), resourceIDs = [UInt32]()
        var info = APKInfo()
        var stack = [String]()
        var offset = u16(2)
        while offset + 8 <= bytes.count {
            let type = u16(offset), headerSize = u16(offset + 2), size = Int(u32(offset + 4))
            guard size >= 8, offset + size <= bytes.count else { break }
            switch type {
            case 0x0001:
                let count = Int(u32(offset + 8)), flags = u32(offset + 16), start = offset + Int(u32(offset + 20))
                let utf8 = flags & 0x100 != 0
                for i in 0..<min(count, 200_000) {
                    var o = start + Int(u32(offset + headerSize + i * 4))
                    if utf8 {
                        o += bytes[o] & 0x80 != 0 ? 2 : 1
                        var n = Int(bytes[o]); o += 1
                        if n & 0x80 != 0 { n = (n & 0x7f) << 8 | Int(bytes[o]); o += 1 }
                        strings.append(o + n <= bytes.count ? String(decoding: bytes[o..<o + n], as: UTF8.self) : "")
                    } else {
                        var n = u16(o); o += 2
                        if n & 0x8000 != 0 { n = (n & 0x7fff) << 16 | u16(o); o += 2 }
                        let units = (0..<n).map { UInt16(u16(o + $0 * 2)) }
                        strings.append(String(decoding: units, as: UTF16.self))
                    }
                }
            case 0x0180:
                resourceIDs = (0..<(size - headerSize) / 4).map { u32(offset + headerSize + $0 * 4) }
            case 0x0102:
                let nameIndex = Int(u32(offset + 20))
                let tag = nameIndex < strings.count ? strings[nameIndex] : ""
                stack.append(tag)
                let attrStart = offset + headerSize + u16(offset + 24), attrSize = u16(offset + 26), attrCount = u16(offset + 28)
                var attrs = [String: String]()
                for a in 0..<attrCount {
                    let o = attrStart + a * max(attrSize, 20)
                    let nameIdx = Int(u32(o + 4)), raw = u32(o + 8), dataType = bytes.indices.contains(o + 15) ? bytes[o + 15] : 0, value = u32(o + 16)
                    var name = nameIdx < strings.count ? strings[nameIdx] : ""
                    if nameIdx < resourceIDs.count, let known = ids[resourceIDs[nameIdx]] { name = known }
                    let text: String
                    switch dataType {
                    case 0x03: text = Int(value) < strings.count ? strings[Int(value)] : ""
                    case 0x10: text = String(Int32(bitPattern: value))
                    case 0x11: text = "0x" + String(value, radix: 16)
                    case 0x12: text = value != 0 ? "true" : "false"
                    case 0x01: text = "@" + String(value, radix: 16)
                    default: text = raw != 0xffff_ffff && Int(raw) < strings.count ? strings[Int(raw)] : String(value)
                    }
                    attrs[name] = text
                }
                switch tag {
                case "manifest":
                    info.package = attrs["package"] ?? ""
                    info.versionCode = attrs["versionCode"] ?? ""
                    info.versionName = attrs["versionName"].flatMap { $0.hasPrefix("@") ? nil : $0 } ?? info.versionCode
                case "uses-sdk":
                    info.minSdk = attrs["minSdkVersion"].flatMap { Int($0) }
                    info.targetSdk = attrs["targetSdkVersion"].flatMap { Int($0) }
                case "uses-permission", "uses-permission-sdk-23":
                    if let name = attrs["name"], !name.isEmpty { info.permissions.append(name) }
                case "application":
                    if let label = attrs["label"], !label.hasPrefix("@") { info.label = label }
                case "category":
                    if attrs["name"] == "android.intent.category.LEANBACK_LAUNCHER" { info.tvReady = true }
                case "uses-feature":
                    if attrs["name"] == "android.software.leanback" { info.tvReady = true }
                default: break
                }
            case 0x0103:
                _ = stack.popLast()
            default: break
            }
            offset += size
        }
        guard info.package.isPackage else { throw Failure("The APK's manifest has no valid package name.") }
        return info
    }
}
