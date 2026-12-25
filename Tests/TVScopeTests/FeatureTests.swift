import XCTest
import CryptoKit
@testable import TVScope

/// 0.3 features: remote queue and gestures, link routing, file server, protocols, health, backup, APK, brands.
final class FeatureTests: XCTestCase {
    func testNowPlaying() {
        func session(_ package: String, _ active: Bool, _ state: Int, _ metadata: String) -> [String] {
            ["package=\(package)", "active=\(active)", "state=PlaybackState {state=\(state), position=0, custom actions=[]}", "metadata: \(metadata)"]
        }
        let video = session("com.google.android.youtube.tv", true, 3, "size=5, description=Cats, dogs and birds, Animal Channel, null")
        let idle = session("com.netflix.ninja", false, 1, "null")
        let playing = NowPlaying.parse(video + idle, foreground: "com.google.android.youtube.tv")
        XCTAssertEqual(playing, NowPlaying(package: "com.google.android.youtube.tv", title: "Cats, dogs and birds", detail: "Animal Channel", state: .playing))
        // Background music wins over the app in front; a paused session elsewhere does not.
        XCTAssertEqual(NowPlaying.parse(video, foreground: "com.example.app")?.package, "com.google.android.youtube.tv")
        let paused = session("com.spotify.tv.android", true, 2, "null")
        XCTAssertEqual(NowPlaying.parse(paused, foreground: "com.example.app"), NowPlaying(package: "com.example.app", state: .open))
        XCTAssertEqual(NowPlaying.parse(paused, foreground: "com.spotify.tv.android"), NowPlaying(package: "com.spotify.tv.android", state: .paused))
        XCTAssertNil(NowPlaying.parse([], foreground: missing))
    }
    func testScreenTimeAndVolume() throws {
        var r = Report()
        try r.ingest(MonitorTests().fixture + "\n" + MonitorTests().inventory + """

        @usage
        beginTime=1798107837334
        com.example.idle 37107491
        @volume
        Muted: false
        Max: 100
        streamVolume:32
        """)
        XCTAssertEqual(r.screenTimeSince, Date(timeIntervalSince1970: 1798107837.334))
        XCTAssertEqual(r.apps.first { $0.package == "com.example.idle" }?.screenTime.map(screenTime), "10 h 18 min")
        XCTAssertNil(r.apps.first { $0.package == "com.android.systemui" }?.screenTime)
        XCTAssertEqual(r.volume, "Volume 32 of 100")
        XCTAssertEqual(screenTime(20), "Under 1 min"); XCTAssertEqual(screenTime(2_190), "36 min")
        r.fields["volume"] = "Muted: true\nMax: 100\nstreamVolume:0"; XCTAssertEqual(r.volume, "Muted")
        XCTAssertNil(Report().volume)
    }
    /// What people watch stays on screen: titles and screen time never reach the readings list, the CSV or the weekly report.
    @MainActor func testViewingDataStaysPrivate() throws {
        var r = Report()
        try r.ingest(MonitorTests().fixture + "\n@front\ncom.example.idle\n@media\npackage=com.example.idle\nactive=true\nstate=PlaybackState {state=3}\nmetadata: description=Secret Show, null, null\n@usage\nbeginTime=1\ncom.example.idle 99000000")
        XCTAssertEqual(r.nowPlaying?.title, "Secret Show")
        XCTAssertFalse("\(r.metricGroups)".contains("Secret Show")); XCTAssertFalse("\(r.metricGroups)".contains("99000000"))
        XCTAssertFalse(Monitor(id: "private-test", fleet: Fleet()).csvLine(r.sample).contains("Secret Show"))
        XCTAssertFalse(r.sample.values.keys.contains { $0.localizedCaseInsensitiveContains("screen") })
        let h = HealthStore(fingerprint: "private-test", persist: false); h.record(r.sample, online: true)
        XCTAssertFalse(h.weeklyReport(name: "TV", model: "M").contains("Secret Show"))
    }
    func testWiFiShares() {
        XCTAssertEqual(WiFiView.share(10, of: 90), "10.0%"); XCTAssertEqual(WiFiView.share(0, of: 2_889_995), "0.00%")
        XCTAssertEqual(WiFiView.share(1, of: 2_889_995), "Under 0.01%"); XCTAssertEqual(WiFiView.share(nil, of: 1), missing)
    }

    func testEventLogTimesAndReasons() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var r = Report()
        r.fields["eventclock"] = "01-01 00:10:00\n12-31 20:10:00.000"
        r.fields["events"] = """
        12-31 23:59:59.900 am_proc_died com.google.android.youtube.tv
        12-31 23:10:00.000 am_crash com.example.app java.lang.IllegalStateException
        01-01 00:00:00.000 am_kill com.google.android.youtube.tv empty for 4176s
        01-01 00:00:00.300 am_proc_died com.google.android.youtube.tv
        01-01 00:09:00.000 am_low_memory 5
        01-01 00:09:30.000 am_unknown x
        """
        r.updateEvents(now: now)
        XCTAssertEqual(r.events.map(\.kind), [.lowMemory, .stopped, .closed, .crash])
        XCTAssertEqual(r.events.map { now.timeIntervalSince($0.date).rounded() }, [60, 600, 600, 3600])
        XCTAssertEqual(r.events[1].reason, "Idle for 1 h 9 min")
        XCTAssertEqual(r.eventsSince, now.addingTimeInterval(-4 * 3600))
    }
    @MainActor func testLoggedCrashesKeepTheirTimeAndDoNotRepeat() {
        let h = HealthStore(fingerprint: "logged-test", persist: false), now = Date()
        h.event("update", "A updated", at: now)
        for _ in 0..<2 { h.logged("crash", "B crashed", at: now.addingTimeInterval(-3600)) }
        XCTAssertEqual(h.events.map(\.detail), ["B crashed", "A updated"])
    }


    @MainActor func testRemoteQueueMergesAndCaps() {
        let m = Monitor(id: "queue-test")
        let r = m.remote
        r.enqueue(.right); r.enqueue(.right); r.enqueue(.right)
        // The first press is already being delivered; later repeats merge into one queued item.
        XCTAssertEqual(r.queue.map(\.key), [.right, .right])
        XCTAssertEqual(r.queue.last?.count, 2)
        for _ in 0..<20 { r.enqueue(.right) }
        XCTAssertEqual(r.queue.last?.count, RemoteRouter.maxRepeat)
        for key in [RemoteKey.up, .down, .left, .ok, .back, .home, .up, .down, .left, .ok] { r.enqueue(key) }
        XCTAssertLessThanOrEqual(r.queue.count, RemoteRouter.maxQueue)
        XCTAssertEqual(r.queue.last?.key, .ok)
        r.enqueue(.ok, long: true)
        XCTAssertEqual(r.queue.last?.long, true)
        XCTAssertGreaterThan(r.flashID, 0)
    }

    @MainActor func testTrackpadMapping() {
        var sent = [(RemoteKey, Int)]()
        let t = TrackpadInterpreter(send: { k, n, _ in sent.append((k, n)) }, raw: { _ in })
        UserDefaults.standard.set(0.5, forKey: "padSensitivity")
        t.move(dx: 100, dy: 0)          // threshold 85 pt → one Right
        t.move(dx: 0, dy: 180)          // two Down
        t.move(dx: -30, dy: 5)          // not enough yet
        XCTAssertEqual(sent.map(\.0), [.right, .down])
        XCTAssertEqual(sent.map(\.1), [1, 2])
        sent = []
        t.reset()
        t.scroll(dx: 0, fingersUp: 200, precise: true)   // fingers up → Up
        XCTAssertEqual(sent.first?.0, .up)
        sent = []
        t.magnify(0.2); t.magnify(-0.2); t.magnify(-0.1)
        XCTAssertEqual(sent.map(\.0), [.volumeUp, .volumeDown])
    }

    func testLinkRouting() {
        func route(_ s: String, _ type: String? = nil, pref: PlayerPreference = .automatic, cast: Bool = true) -> MediaRoute {
            MediaLinks.route(s, contentType: type, preference: pref, castAvailable: cast)
        }
        XCTAssertEqual(route("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42"), .youtube(id: "dQw4w9WgXcQ", start: 42))
        XCTAssertEqual(route("https://youtu.be/dQw4w9WgXcQ"), .youtube(id: "dQw4w9WgXcQ", start: nil))
        XCTAssertEqual(route("https://youtube.com/shorts/abcdefghijk"), .youtube(id: "abcdefghijk", start: nil))
        XCTAssertEqual(route("https://www.netflix.com/watch/123"), .protected(service: "Netflix"))
        let hls = URL(string: "https://cdn.example.com/live/index.m3u8")!
        XCTAssertEqual(route(hls.absoluteString), .cast(hls, type: "application/x-mpegURL"))
        if case .invalid = route(hls.absoluteString, cast: false) {} else { XCTFail("HLS without Cast must be refused") }
        let mp4 = URL(string: "https://example.com/v.mp4")!
        XCTAssertEqual(route(mp4.absoluteString), .cast(mp4, type: "video/mp4"))
        XCTAssertEqual(route(mp4.absoluteString, pref: .tvPlayer), .player(mp4, type: "video/mp4"))
        XCTAssertEqual(route(mp4.absoluteString, cast: false), .player(mp4, type: "video/mp4"))
        let page = URL(string: "https://example.com/watch")!
        XCTAssertEqual(route(page.absoluteString, "text/html; charset=utf-8"), .webPage)
        XCTAssertEqual(route(page.absoluteString, "video/webm"), .cast(page, type: "video/webm"))
        if case .invalid = route("ftp://example.com/a.mp4") {} else { XCTFail() }
        if case .invalid = route("not a link") {} else { XCTFail() }
        XCTAssertEqual(MediaLinks.shellSafe(URL(string: "https://a.example/x'y;rm")!), "'https://a.example/x%27y;rm'")
        XCTAssertEqual(MediaLinks.shellType("video/mp4'; reboot"), "video/mp4reboot")
        XCTAssertEqual(MediaLinks.shellType("bad"), "video/*")
    }

    func testRangeParsing() {
        XCTAssertEqual(LocalFileServer.range("bytes=0-99", size: 1000), 0...99)
        XCTAssertEqual(LocalFileServer.range("bytes=900-", size: 1000), 900...999)
        XCTAssertEqual(LocalFileServer.range("bytes=-100", size: 1000), 900...999)
        XCTAssertEqual(LocalFileServer.range("bytes=0-5000", size: 1000), 0...999)
        XCTAssertNil(LocalFileServer.range("bytes=2000-", size: 1000))
        XCTAssertNil(LocalFileServer.range("items=0-1", size: 1000))
        XCTAssertNil(LocalFileServer.range(nil, size: 1000))
    }

    func testFileServerServesRangesOnlyWithToken() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("tvm-\(UUID().uuidString).mp4")
        try Data((0..<1000).map { UInt8($0 % 256) }).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let server = try LocalFileServer(file: file, allowedHost: "127.0.0.1", contentType: "video/mp4")
        let port = try await server.start()
        defer { server.stop() }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/\(server.token)/media.mp4")!)
        request.setValue("bytes=10-19", forHTTPHeaderField: "Range")
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = try XCTUnwrap(response as? HTTPURLResponse)
        XCTAssertEqual(http.statusCode, 206)
        XCTAssertEqual(http.value(forHTTPHeaderField: "Content-Range"), "bytes 10-19/1000")
        XCTAssertEqual([UInt8](data), (10..<20).map { UInt8($0) })
        let (_, wrong) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/nottoken/media.mp4")!)
        XCTAssertEqual((wrong as? HTTPURLResponse)?.statusCode, 404)
    }

    func testProtobufAndMessages() {
        XCTAssertEqual([UInt8](Proto.varint(300)), [0xac, 0x02])
        var i = 0
        XCTAssertEqual(Proto.readVarint(Data([0xac, 0x02]), &i), 300)
        // RemoteKeyInject{key_code: 19 (DPAD_UP), direction: SHORT}
        XCTAssertEqual([UInt8](GoogleRemote.keyInject(19, direction: 3)), [0x52, 0x04, 0x08, 0x13, 0x10, 0x03])
        let configure = GoogleRemote.configure()
        let inner = Proto.bytesField(configure, 1)!
        XCTAssertEqual(Proto.intField(inner, 1), 622)
        XCTAssertEqual(Proto.bytesField(Proto.bytesField(inner, 2)!, 5).map { String(decoding: $0, as: UTF8.self) }, "atvremote")
        let frame = CastSession.encode(source: "sender-0", destination: "receiver-0", namespace: CastSession.NS.receiver, payload: #"{"type":"LAUNCH","appId":"CC1AD845","requestId":3}"#)
        let decoded = CastSession.decode(frame)
        XCTAssertEqual(decoded?.namespace, CastSession.NS.receiver)
        XCTAssertEqual(decoded?.payload["appId"] as? String, "CC1AD845")
        XCTAssertEqual(decoded?.payload["requestId"] as? Int, 3)
        XCTAssertNil(CastSession.decode(Data([0xff, 0xff])))
    }

    func testPairingSecret() throws {
        let cm = Data(repeating: 0xab, count: 256), sm = Data(repeating: 0xcd, count: 256), e = Data([1, 0, 1])
        var h = SHA256()
        for part in [cm, e, sm, e, Data([0x12, 0x34])] { h.update(data: part) }
        let digest = Data(h.finalize())
        let code = String(format: "%02X", digest[0]) + "1234"
        XCTAssertEqual(pairingSecret(clientModulus: cm, clientExponent: e, serverModulus: sm, serverExponent: e, code: code), digest)
        XCTAssertEqual(pairingSecret(clientModulus: cm, clientExponent: e, serverModulus: sm, serverExponent: e, code: code.lowercased()), digest)
        let wrong = String(format: "%02X", digest[0] ^ 0xff) + "1234"
        XCTAssertNil(pairingSecret(clientModulus: cm, clientExponent: e, serverModulus: sm, serverExponent: e, code: wrong), "typo must be caught by the check byte")
        XCTAssertNil(pairingSecret(clientModulus: cm, clientExponent: e, serverModulus: sm, serverExponent: e, code: "12"))
        XCTAssertEqual(hexData("0abc"), Data([0x0a, 0xbc])); XCTAssertEqual(hexData("abc"), Data([0x0a, 0xbc])); XCTAssertNil(hexData("zz"))

        let key = try XCTUnwrap(SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, nil))
        let der = try XCTUnwrap(SecKeyCopyExternalRepresentation(try XCTUnwrap(SecKeyCopyPublicKey(key)), nil) as Data?)
        let parts = try XCTUnwrap(rsaParts(der))
        XCTAssertEqual(parts.modulus.count, 256); XCTAssertEqual(parts.exponent, Data([1, 0, 1]))
    }

    @MainActor func testHealthFolderMovesFromOldName() throws {
        let fm = FileManager.default, base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: base) }
        let old = base.appendingPathComponent(OldName.folder)
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: old.appendingPathComponent("health-x.json"))
        let moved = HealthStore.folder(in: base).appendingPathComponent("health-x.json")
        XCTAssertEqual(try Data(contentsOf: moved), Data("a".utf8))
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("b".utf8).write(to: old.appendingPathComponent("health-x.json"))
        _ = HealthStore.folder(in: base)
        XCTAssertEqual(try Data(contentsOf: moved), Data("a".utf8), "existing TVScope history is never overwritten")
    }

    @MainActor func testHealthStore() {
        let h = HealthStore(fingerprint: "unit", persist: false)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<5 { h.record(Sample(time: start, values: ["CPU": Double(10 * i), "Memory": 50]), online: true, now: start.addingTimeInterval(Double(i))) }
        h.record(Sample(values: ["CPU": 90]), online: true, now: start.addingTimeInterval(61))   // next minute flushes the first
        XCTAssertEqual(h.points.count, 1)
        XCTAssertEqual(h.points.first?.cpu, 20)
        XCTAssertEqual(h.points.first?.online, true)
        h.event("restart", "The TV restarted", at: start)
        h.event("restart", "The TV restarted", at: start.addingTimeInterval(10))   // collapsed
        XCTAssertEqual(h.events.count, 1)
        h.watchUpdates([AppInfo(package: "com.example.a", versionCode: "1")], now: start)
        XCTAssertTrue(h.updates.isEmpty, "first inventory is the baseline")
        h.watchUpdates([AppInfo(package: "com.example.a", versionCode: "2")], now: start.addingTimeInterval(100))
        XCTAssertEqual(h.updates.map(\.version), ["2"])
        let html = h.weeklyReport(name: "Den <TV>", model: "Hisense 55A6H", now: start.addingTimeInterval(200))
        XCTAssertTrue(html.contains("Den &lt;TV>")); XCTAssertTrue(html.contains("Restarts"))
        XCTAssertFalse(html.contains("192.168."))
        let many = (0..<1000).map { HealthStore.Point(time: start.addingTimeInterval(Double($0) * 60), cpu: Double($0 % 100), memory: 40, wifi: nil, temperature: nil, storage: nil, online: true) }
        XCTAssertLessThanOrEqual(downsample(many, to: 480).count, 480)
    }

    func testSettingsBackupDiff() {
        let current = ["font_scale": "1.0", "screen_off_timeout": "600000"]
        let saved = ["font_scale": "1.15", "screen_off_timeout": "600000", "unknown_key": "1"]
        let diff = SettingsBackup.diff(current: current, saved: saved)
        XCTAssertEqual(diff.map(\.0), [.font])
        XCTAssertEqual(diff.first?.1, "1.0"); XCTAssertEqual(diff.first?.2, "1.15")
        XCTAssertTrue(SettingsBackup.diff(current: current, saved: ["font_scale": "9.9"]).isEmpty, "values outside the allowed choices are ignored")
    }

    func testAPKManifestParser() throws {
        let data = AXML.manifest(package: "com.example.tvapp", versionName: "2.5.1", versionCode: 251,
                                 permissions: ["android.permission.INTERNET", "android.permission.RECORD_AUDIO"], leanback: true)
        let info = try APKReader.parse(data)
        XCTAssertEqual(info.package, "com.example.tvapp")
        XCTAssertEqual(info.versionName, "2.5.1"); XCTAssertEqual(info.versionCode, "251")
        XCTAssertEqual(info.permissions.count, 2); XCTAssertEqual(info.dangerous, ["RECORD_AUDIO"])
        XCTAssertTrue(info.tvReady)
        XCTAssertThrowsError(try APKReader.parse(Data([1, 2, 3, 4, 5, 6, 7, 8, 9])))
    }

    func testBrandsAndHiding() throws {
        var hisense = Report()
        try hisense.ingest(MonitorTests().fixture + "\n@id\nro.product.manufacturer: hisense\nro.product.model: 55A6H\n")
        XCTAssertFalse(hisense.isSony)
        XCTAssertEqual(hisense.brandModel, "Hisense 55A6H")
        XCTAssertEqual(Area.display.title(sony: hisense.isSony), "Display & Sound")
        var sony = Report()
        try sony.ingest(MonitorTests().fixture + "\n@id\nro.product.manufacturer: Sony\nro.product.model: BRAVIA 4K VH21\nro.boot.product.hardware.sku: KD-50X80K\n")
        XCTAssertTrue(sony.isSony); XCTAssertEqual(sony.brandModel, "Sony BRAVIA KD-50X80K")
        XCTAssertEqual(Area.display.title(sony: true), "BRAVIA & Display")
        XCTAssertEqual(AppInfo(package: "com.hisense.smartfactory", system: true).category, "Hisense app")
        XCTAssertEqual(AppInfo(package: "com.sony.dtv.tvx", system: true).category, "Sony app")
        XCTAssertEqual(AppInfo(package: "com.example.app").category, "Your app")
        XCTAssertEqual(Report().brandModel, "Android TV")
    }

    @MainActor func testMemorySplitAndPagingAlert() throws {
        let m = Monitor(id: "mem-test")
        try m.report.ingest(MonitorTests().fixture)
        let v = m.report.sample.values
        XCTAssertNotNil(v["Apps MiB"]); XCTAssertNotNil(v["Cached apps MiB"]); XCTAssertNotNil(v["System MiB"])
        m.checkAlerts()
        XCTAssertFalse(m.alerts.contains("Heavy memory paging"), "a full swap alone is normal")
        m.report.sample.values["Swap in/s"] = 1200; m.report.sample.values["Swap out/s"] = 900
        m.checkAlerts()
        XCTAssertTrue(m.alerts.contains("Heavy memory paging"))
    }

    func testScheduleText() {
        XCTAssertEqual(Schedule(fingerprint: "x", action: .standby, hour: 7, minute: 5, days: Set(1...7)).timeText, "07:05")
        XCTAssertEqual(Schedule(fingerprint: "x", action: .standby, hour: 0, minute: 0, days: Set(1...7)).daysText, "Every day")
        XCTAssertEqual(Schedule(fingerprint: "x", action: .tuneUp, hour: 0, minute: 0, days: [2, 3, 4, 5, 6]).daysText, "Weekdays")
    }

    /// Read-only: pulls one installed APK from the TV and parses its manifest.
    func testLiveAPKFromTV() async throws {
        guard ProcessInfo.processInfo.environment["TV_LIVE"] == "1" else { throw XCTSkip("Opt-in authorized TV required") }
        let rows = try await Bridge.run(["devices", "-l"]).lines
        let line = try XCTUnwrap(rows.first { $0.contains("transport_id:") })
        let target = try XCTUnwrap(line.match(#"(?<=transport_id:)\d+"#))
        let path = try await Bridge.run(["-t", target, "shell", "pm path com.android.tv.settings"]).lines.first { $0.hasPrefix("package:") }
        let remote = String(try XCTUnwrap(path).dropFirst(8)).clean
        let local = FileManager.default.temporaryDirectory.appendingPathComponent("tvm-live.apk")
        try? FileManager.default.removeItem(at: local)
        _ = try await Bridge.run(["-t", target, "pull", remote, local.path], timeout: 120)
        defer { try? FileManager.default.removeItem(at: local) }
        let info = try APKReader.read(local)
        print("LIVE-APK", info.package, info.versionName, info.versionCode, info.permissions.count, info.dangerous, info.tvReady)
        XCTAssertEqual(info.package, "com.android.tv.settings")
        XCTAssertFalse(info.versionCode.isEmpty)
    }
}

/// Builds a minimal Android binary XML manifest for parser tests.
enum AXML {
    static func manifest(package: String, versionName: String, versionCode: Int, permissions: [String], leanback: Bool) -> Data {
        var strings = ["versionCode", "versionName", "label", "name", "package", "manifest", "uses-permission", "application", "category", "uses-feature",
                       package, versionName, "android.software.leanback"]
        let permBase = strings.count
        strings += permissions
        func u16(_ v: Int) -> [UInt8] { [UInt8(v & 0xff), UInt8(v >> 8 & 0xff)] }
        func u32(_ v: UInt32) -> [UInt8] { [UInt8(v & 0xff), UInt8(v >> 8 & 0xff), UInt8(v >> 16 & 0xff), UInt8(v >> 24 & 0xff)] }
        // String pool (UTF-16)
        var body = [UInt8](), offsets = [UInt8]()
        for s in strings {
            offsets += u32(UInt32(body.count))
            let units = Array(s.utf16)
            body += u16(units.count); for u in units { body += u16(Int(u)) }; body += u16(0)
        }
        while body.count % 4 != 0 { body.append(0) }
        let poolHeader = 28
        var pool = u16(0x0001) + u16(poolHeader) + u32(UInt32(poolHeader + offsets.count + body.count)) + u32(UInt32(strings.count)) + u32(0) + u32(0) + u32(UInt32(poolHeader + offsets.count)) + u32(0)
        pool += offsets + body
        // Resource map for android: attribute names
        let ids: [UInt32] = [0x0101_021b, 0x0101_021c, 0x0101_0001, 0x0101_0003]
        let resmap = u16(0x0180) + u16(8) + u32(UInt32(8 + ids.count * 4)) + ids.flatMap(u32)
        func attr(_ name: Int, string: Int? = nil, int: Int? = nil) -> [UInt8] {
            let raw: UInt32 = string.map(UInt32.init) ?? 0xffff_ffff
            let type: UInt8 = string != nil ? 0x03 : 0x10
            let data = UInt32(string ?? int ?? 0)
            return u32(0xffff_ffff) + u32(UInt32(name)) + u32(raw) + u16(8) + [0, type] + u32(data)
        }
        func start(_ tag: Int, _ attrs: [[UInt8]]) -> [UInt8] {
            u16(0x0102) + u16(16) + u32(UInt32(36 + 20 * attrs.count)) + u32(1) + u32(0xffff_ffff)
                + u32(0xffff_ffff) + u32(UInt32(tag)) + u16(20) + u16(20) + u16(attrs.count) + u16(0) + u16(0) + u16(0) + attrs.flatMap { $0 }
        }
        func end(_ tag: Int) -> [UInt8] { u16(0x0103) + u16(16) + u32(24) + u32(1) + u32(0xffff_ffff) + u32(0xffff_ffff) + u32(UInt32(tag)) }
        var xml = start(5, [attr(4, string: 10), attr(0, int: versionCode), attr(1, string: 11)])
        for (i, _) in permissions.enumerated() { xml += start(6, [attr(3, string: permBase + i)]) + end(6) }
        if leanback { xml += start(9, [attr(3, string: 12)]) + end(9) }
        xml += start(7, []) + end(7) + end(5)
        let content = pool + resmap + xml
        return Data(u16(0x0003) + u16(8) + u32(UInt32(8 + content.count)) + content)
    }
}
