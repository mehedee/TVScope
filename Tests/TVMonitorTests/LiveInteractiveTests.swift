import XCTest
@testable import TVMonitor

/// Opt-in (TV_LIVE_INTERACTIVE=1): navigation keys, capture and short test media on a real TV.
/// No settings, installs, power changes or data changes. Restores the previous app at the end.
final class LiveInteractiveTests: XCTestCase {
    var target = "", host = ""

    override func setUp() async throws {
        guard ProcessInfo.processInfo.environment["TV_LIVE_INTERACTIVE"] == "1" else { throw XCTSkip("Opt-in interactive TV test") }
        let rows = try await Bridge.run(["devices", "-l"]).lines
        let line = try XCTUnwrap(rows.first { $0.contains("transport_id:") && $0.contains(" device ") })
        target = try XCTUnwrap(line.match(#"(?<=transport_id:)\d+"#))
        host = try XCTUnwrap(line.words.first?.components(separatedBy: ":").first)
    }

    func testKeyChannelLatency() async throws {
        let channel = KeyChannel(target: target)
        defer { Task { await channel.stop() } }
        try await channel.run("true")   // warm up
        var times = [Double]()
        for i in 0..<10 {
            let t = Date()
            try await channel.run("input keyevent \(i % 2 == 0 ? 22 : 21)")
            times.append(Date().timeIntervalSince(t) * 1000)
        }
        var spawn = [Double]()
        for i in 0..<4 {
            let t = Date()
            _ = try await Bridge.run(["-t", target, "shell", "input keyevent \(i % 2 == 0 ? 22 : 21)"])
            spawn.append(Date().timeIntervalSince(t) * 1000)
        }
        let avg = times.reduce(0, +) / Double(times.count), avgSpawn = spawn.reduce(0, +) / Double(spawn.count)
        print("LIVE-LATENCY persistent avg \(Int(avg)) ms (min \(Int(times.min()!)) max \(Int(times.max()!))) · per-process avg \(Int(avgSpawn)) ms")
        XCTAssertLessThan(avg, avgSpawn)
    }

    func testScreenshotAndRecording() async throws {
        let data = try await Bridge.runData(["-t", target, "exec-out", "screencap", "-p"], timeout: 20)
        let image = try XCTUnwrap(NSImage(data: data))
        print("LIVE-SCREENSHOT \(Int(image.size.width))x\(Int(image.size.height)) \(data.count / 1024) KiB")
        let remote = "/data/local/tmp/tv-monitor-capture.mp4"
        let local = FileManager.default.temporaryDirectory.appendingPathComponent("tvm-rec.mp4")
        try? FileManager.default.removeItem(at: local)
        _ = try await Bridge.run(["-t", target, "shell", "screenrecord --time-limit 3 \(remote)"], timeout: 30)
        _ = try await Bridge.run(["-t", target, "pull", remote, local.path], timeout: 60)
        _ = try await Bridge.run(["-t", target, "shell", "rm -f \(remote)"])
        let size = (try FileManager.default.attributesOfItem(atPath: local.path)[.size] as? NSNumber)?.intValue ?? 0
        print("LIVE-RECORD \(size / 1024) KiB")
        XCTAssertGreaterThan(size, 10_000)
        let left = try await Bridge.run(["-t", target, "shell", "ls \(remote) 2>/dev/null || echo gone"])
        XCTAssertTrue(left.contains("gone"), "recording removed from the TV")
        try? FileManager.default.removeItem(at: local)
    }

    @MainActor func testCastStreamsAndLocalFile() async throws {
        let before = try await Bridge.run(["-t", target, "shell", "dumpsys activity activities | grep -m1 mResumedActivity"])
        let previous = before.match(#"[a-z][a-z0-9_.]+(?=/)"#)
        func restore() async { if let previous, previous.isPackage { _ = try? await Bridge.run(["-t", target, "shell", "monkey -p \(previous) -c android.intent.category.LEANBACK_LAUNCHER 1"]) } }

        func play(_ url: URL, _ type: String, _ label: String) async throws {
            let cast = CastSession(host: host)
            let t = Date()
            try await cast.load(url, contentType: type, title: "TV-Monitor test")
            for _ in 0..<40 where cast.state != "Playing" { try await Task.sleep(for: .milliseconds(250)) }
            let readyAfter = Date().timeIntervalSince(t)
            print("LIVE-CAST \(label): \(cast.state) after \(String(format: "%.1f", readyAfter)) s")
            XCTAssertEqual(cast.state, "Playing", label)
            try await Task.sleep(for: .seconds(2))
            try await cast.control("PAUSE")
            try await Task.sleep(for: .milliseconds(800))
            XCTAssertEqual(cast.state, "Paused", label)
            await cast.stopApp()
        }
        do { try await runAll(play) } catch { await restore(); throw error }
        await restore()
    }

    @MainActor func runAll(_ play: (URL, String, String) async throws -> Void) async throws {
        try await play(URL(string: "https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4")!, "video/mp4", "MP4 link")
        try await play(URL(string: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8")!, "application/x-mpegURL", "HLS stream")

        // Local file: download a small sample to the Mac, then serve it to the TV only.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("tvm-sample.mp4")
        if !FileManager.default.fileExists(atPath: file.path) {
            let (data, _) = try await URLSession.shared.data(from: URL(string: "https://samplelib.com/lib/preview/mp4/sample-5s.mp4")!)
            try data.write(to: file)
        }
        let server = try LocalFileServer(file: file, allowedHost: host, contentType: "video/mp4")
        let port = try await server.start()
        defer { server.stop() }
        let mac = try XCTUnwrap(Discovery.localAddress(near: host))
        try await play(URL(string: "http://\(mac):\(port)/\(server.token)/media.mp4")!, "video/mp4", "Local file")
    }
}

/// Opt-in (TV_LIVE_PAIR=1): pairs with the Google TV Remote service using a code typed by a person,
/// presses Right/Left over the remote protocol and measures latency. Removes the test credential afterwards.
final class LivePairingTests: XCTestCase {
    @MainActor func testGooglePairingAndKeys() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["TV_LIVE_PAIR"] == "1", let codeFile = env["TVM_CODE_FILE"] else { throw XCTSkip("Opt-in pairing test") }
        let rows = try await Bridge.run(["devices", "-l"]).lines
        let host = try XCTUnwrap(rows.first { $0.contains("transport_id:") }?.words.first?.components(separatedBy: ":").first)
        defer { RemoteCredential.remove() }
        let pairing = GooglePairing(host: host)
        try await pairing.start()
        print("PAIR-WAITING"); fflush(stdout)
        var code = ""
        for _ in 0..<360 {
            if let text = try? String(contentsOfFile: codeFile, encoding: .utf8), text.trimmingCharacters(in: .whitespacesAndNewlines).count == 6 { code = text.trimmingCharacters(in: .whitespacesAndNewlines); break }
            try await Task.sleep(for: .milliseconds(500))
        }
        try? FileManager.default.removeItem(atPath: codeFile)
        XCTAssertEqual(code.count, 6, "no code entered")
        try await pairing.finish(code: code)
        print("PAIR-OK")
        let remote = GoogleRemote(host: host)
        try await remote.connect()
        XCTAssertTrue(remote.ready)
        var times = [Double]()
        for i in 0..<6 {
            let t = Date()
            try await remote.press(i % 2 == 0 ? 22 : 21)
            times.append(Date().timeIntervalSince(t) * 1000)
            try await Task.sleep(for: .milliseconds(250))
        }
        print("LIVE-GOOGLE-REMOTE send avg \(String(format: "%.1f", times.reduce(0, +) / Double(times.count))) ms, max \(String(format: "%.1f", times.max()!)) ms, screenOn \(String(describing: remote.screenOn))")
        remote.close()
    }
}
