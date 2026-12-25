import XCTest
@testable import TVScope

/// Uses throwaway settings and Keychain names; never the user's own.
final class RenameTests: XCTestCase {
    func testSettingsCopyOnceWithoutOverwriting() throws {
        let suite = "tvscope-test-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("Expert", forKey: "controlLevel")
        OldName.copySettings(from: nil, to: defaults)
        OldName.copySettings(from: ["controlLevel": "Standard", "interval": 10, "notificationsAsked": true], to: defaults)
        XCTAssertEqual(defaults.string(forKey: "controlLevel"), "Expert", "newer values win")
        XCTAssertEqual(defaults.integer(forKey: "interval"), 10)
        XCTAssertNil(defaults.object(forKey: "notificationsAsked"), "the new app ID must ask macOS again")
        defaults.removeObject(forKey: "interval")
        OldName.copySettings(from: ["interval": 30], to: defaults)
        XCTAssertNil(defaults.object(forKey: "interval"), "copied once only")
    }
    func testPairingCarriesOver() throws {
        let id = UUID().uuidString, new = "tvscope-test-new-\(id)", old = "tvscope-test-old-\(id)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        defer { RemoteCredential.remove(service: new, old: old, defaults: defaults); defaults.removePersistentDomain(forName: id) }
        XCTAssertNil(RemoteCredential.load(service: new, old: old))
        try RemoteCredential.save(.init(p12: Data([1]), password: "test", modulus: "aa"), service: old)
        XCTAssertEqual(RemoteCredential.load(service: new, old: old)?.modulus, "aa")
        XCTAssertEqual(RemoteCredential.load(service: new, old: "none-\(id)")?.modulus, "aa", "copied to the new name")
        XCTAssertEqual(RemoteCredential.load(service: old, old: "none-\(id)")?.modulus, "aa", "old entry stays for going back")
        try RemoteCredential.save(.init(p12: Data([2]), password: "test", modulus: "bb"), service: new)
        XCTAssertEqual(RemoteCredential.load(service: new, old: old)?.modulus, "bb", "the new entry wins")
        RemoteCredential.remove(service: new, old: old, defaults: defaults)
        XCTAssertNil(RemoteCredential.load(service: new, old: old), "forgetting removes both")
    }
    /// A misspelt symbol draws nothing, so check every name used in the source.
    func testSymbolsExist() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/TVScope")
        let pattern = try NSRegularExpression(pattern: #"(?:systemImage|symbol|systemName): "([a-z0-9.]+)"|case [.a-zA-Z, ]+: ?"([a-z0-9]+(?:\.[a-z0-9]+)+)""#)
        var bad = [String]()
        for file in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) ?? Range(match.range(at: 2), in: text) else { continue }
                let name = String(text[range])
                if !name.hasPrefix("com."), NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil { bad.append("\(file.lastPathComponent): \(name)") }
            }
        }
        XCTAssertEqual(bad, [])
    }
}
