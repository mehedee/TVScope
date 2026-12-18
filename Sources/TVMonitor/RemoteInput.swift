import SwiftUI
import AppKit

/// A persistent `adb shell` used only for key presses, so each press skips process start-up (~60 ms → a few ms).
actor KeyChannel {
    let target: String
    private var process: Process?
    private var input: FileHandle?
    private var counter = 0
    private let lines = LineBuffer()
    private var waiting = [Int: CheckedContinuation<Void, Error>]()

    init(target: String) { self.target = target }

    /// Runs one shell line and waits for its completion marker.
    func run(_ command: String, timeout: Double = 4) async throws {
        try ensure()
        counter += 1
        let n = counter, line = "\(command); echo @k\(n)\n"
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            waiting[n] = cont
            do { try input?.write(contentsOf: Data(line.utf8)) } catch {
                waiting[n] = nil; cont.resume(throwing: error); return
            }
            Task { try? await Task.sleep(for: .seconds(timeout)); self.expire(n) }
        }
    }

    private func expire(_ n: Int) {
        guard let cont = waiting.removeValue(forKey: n) else { return }
        cont.resume(throwing: Failure("The TV didn't answer the key press."))
        stop()
    }

    fileprivate func marker(_ n: Int) { waiting.removeValue(forKey: n)?.resume() }

    private func ensure() throws {
        if process?.isRunning == true, input != nil { return }
        guard let binary = Bridge.binary else { throw Failure("ADB is missing from TV-Monitor.app.") }
        let p = Process(), out = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: binary)
        p.arguments = ["-t", target, "shell"]
        p.standardInput = inp; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        let buffer = lines
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { return }
            if data.isEmpty { handle.readabilityHandler = nil; Task { await self.ended() }; return }
            for n in buffer.markers(data) { Task { await self.marker(n) } }
        }
        p.terminationHandler = { [weak self] _ in Task { await self?.ended() } }
        try p.run()
        process = p; input = inp.fileHandleForWriting
    }

    private func ended() {
        process = nil; input = nil
        for cont in waiting.values { cont.resume(throwing: Failure("The key channel closed.")) }
        waiting.removeAll()
    }

    func stop() {
        try? input?.close()
        if process?.isRunning == true { process?.terminate() }
        ended()
    }
}

/// Splits shell output into lines across chunk boundaries and returns completion markers.
final class LineBuffer: @unchecked Sendable {
    private var pending = ""
    private let lock = NSLock()
    func markers(_ data: Data) -> [Int] {
        lock.lock(); defer { lock.unlock() }
        pending += String(decoding: data, as: UTF8.self)
        var found = [Int]()
        while let r = pending.range(of: "\n") {
            let line = pending[..<r.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            pending.removeSubrange(..<r.upperBound)
            if line.hasPrefix("@k"), let n = Int(line.dropFirst(2)) { found.append(n) }
        }
        return found
    }
}

/// Sends remote keys over the fastest available transport, merging bursts so the TV never lags behind.
@MainActor final class RemoteRouter: ObservableObject {
    enum Transport: String, CaseIterable, Identifiable {
        case auto = "Automatic", adb = "ADB", google = "Google TV Remote"
        var id: String { rawValue }
        var detail: String {
            switch self {
            case .auto: "Uses the Google TV Remote connection when paired, otherwise ADB."
            case .adb: "Sends keys through ADB's persistent shell. Works on every Android TV."
            case .google: "Uses the same protocol as the Google TV phone app. Needs a one-time pairing code."
            }
        }
    }
    struct Item: Equatable { var key: RemoteKey; var count: Int; var long: Bool }

    weak var monitor: Monitor?
    @Published var flash: RemoteKey?
    @Published var flashID = 0
    @Published var latency: Double?
    @Published var active = "ADB"
    @Published var queue = [Item]()
    @Published var google: GoogleRemote?
    private var channel: KeyChannel?
    private var draining = false
    static let maxRepeat = 6, maxQueue = 8

    init(monitor: Monitor) { self.monitor = monitor }

    var transport: Transport { Transport(rawValue: UserDefaults.standard.string(forKey: "remoteTransport") ?? "") ?? .auto }

    func attach(transport id: String) {
        Task { await channel?.stop() }
        channel = KeyChannel(target: id)
        connectGoogle()
    }

    /// Opens the Google TV Remote session in the background when this TV was paired before.
    func connectGoogle() {
        guard transport != .adb, let host = monitor?.host, GoogleRemote.isPaired(host: host), google == nil else { updateActive(); return }
        let remote = GoogleRemote(host: host)
        Task {
            do { try await remote.connect(); google = remote }
            catch { google = nil; monitor?.health?.event("remote", "Google TV Remote unavailable: \(error.localizedDescription)") }
            updateActive()
        }
    }

    func close() async {
        await channel?.stop(); channel = nil
        google?.close(); google = nil
        queue.removeAll()
    }

    private func updateActive() {
        active = useGoogle ? "Google TV Remote" : "ADB"
    }
    private var useGoogle: Bool { transport != .adb && google?.ready == true }

    /// Queues a key. Repeats of the same key merge and are capped, so a fast swipe can't build a backlog.
    func enqueue(_ key: RemoteKey, count: Int = 1, long: Bool = false) {
        flash = key; flashID += 1
        if !long, let last = queue.indices.last, queue[last].key == key, !queue[last].long, !draining || last > 0 {
            queue[last].count = min(queue[last].count + count, Self.maxRepeat)
        } else {
            queue.append(Item(key: key, count: min(count, Self.maxRepeat), long: long))
        }
        if queue.count > Self.maxQueue { queue.removeFirst(queue.count - Self.maxQueue) }
        drain()
    }

    /// Drops queued presses, e.g. when the pointer stops.
    func cancelPending() { if queue.count > 1 { queue.removeLast(queue.count - 1) } }

    private func drain() {
        guard !draining else { return }
        draining = true
        Task {
            while let item = queue.first {
                await deliver(item)
                if !queue.isEmpty { queue.removeFirst() }
            }
            draining = false
        }
    }

    private func deliver(_ item: Item) async {
        let start = Date()
        do {
            if useGoogle, let google {
                try await google.press(item.key.rawValue, count: item.count, long: item.long)
            } else {
                guard let channel else { throw Failure("Connect to the TV first.") }
                let codes = Array(repeating: String(item.key.rawValue), count: item.count).joined(separator: " ")
                try await channel.run("input keyevent \(item.long ? "--longpress " : "")\(codes)")
            }
            let ms = Date().timeIntervalSince(start) * 1000 / Double(max(item.count, 1))
            latency = latency.map { $0 * 0.7 + ms * 0.3 } ?? ms
        } catch {
            if useGoogle { google?.close(); google = nil; updateActive() }
            monitor?.notice = error.localizedDescription
        }
    }

    /// Text and extra keys (delete, play/pause) always go through ADB.
    func raw(_ command: String) async {
        do {
            guard let channel else { throw Failure("Connect to the TV first.") }
            try await channel.run(command)
        } catch { monitor?.notice = error.localizedDescription }
    }
}

// MARK: - Trackpad

struct GestureSettings {
    @AppStorage("padSensitivity") var sensitivity = 0.5
    @AppStorage("padInvertScroll") var invertScroll = false
    @AppStorage("padPinchVolume") var pinchVolume = true
    @AppStorage("padTwoFingerTapHome") var doubleTapHome = true
    /// Points of pointer travel per arrow press: 140 (slow) … 30 (fast).
    var threshold: CGFloat { CGFloat(140 - sensitivity * 110) }
}

/// Turns pointer, scroll, click and gesture input into remote keys.
@MainActor final class TrackpadInterpreter {
    var send: (RemoteKey, Int, Bool) -> Void
    var raw: (String) -> Void
    var settings = GestureSettings()
    private var ax: CGFloat = 0, ay: CGFloat = 0
    private var zoom: CGFloat = 0, turn: CGFloat = 0

    init(send: @escaping (RemoteKey, Int, Bool) -> Void, raw: @escaping (String) -> Void) { self.send = send; self.raw = raw }

    /// Accumulates movement and emits arrows along the dominant axis.
    func move(dx: CGFloat, dy: CGFloat, scale: CGFloat = 1) {
        let t = settings.threshold * scale
        ax += dx; ay += dy
        if abs(ax) >= abs(ay) {
            let n = Int(abs(ax) / t)
            if n > 0 { send(ax > 0 ? .right : .left, n, false); ax -= CGFloat(n) * t * (ax > 0 ? 1 : -1); ay = 0 }
        } else {
            let n = Int(abs(ay) / t)
            if n > 0 { send(ay > 0 ? .down : .up, n, false); ay -= CGFloat(n) * t * (ay > 0 ? 1 : -1); ax = 0 }
        }
    }
    func reset() { ax = 0; ay = 0; zoom = 0; turn = 0 }

    /// Two-finger scroll; dy > 0 means the fingers moved up.
    func scroll(dx: CGFloat, fingersUp dy: CGFloat, precise: Bool) {
        let sign: CGFloat = settings.invertScroll ? -1 : 1
        move(dx: -dx * sign, dy: -dy * sign, scale: precise ? 0.6 : 0.08)
    }
    func magnify(_ amount: CGFloat) {
        guard settings.pinchVolume else { return }
        zoom += amount
        if abs(zoom) > 0.18 { send(zoom > 0 ? .volumeUp : .volumeDown, 1, false); zoom = 0 }
    }
    func rotate(_ degrees: CGFloat) {
        turn += degrees
        if abs(turn) > 20 { send(turn > 0 ? .volumeDown : .volumeUp, 1, false); turn = 0 }
    }
    func key(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 123: send(.left, 1, false)
        case 124: send(.right, 1, false)
        case 125: send(.down, 1, false)
        case 126: send(.up, 1, false)
        case 36, 76: send(.ok, 1, false)
        case 51: raw("input keyevent 67")
        case 49: raw("input keyevent 85")
        case 115: send(.home, 1, false)
        default:
            guard let text = event.characters, !text.isEmpty, !event.modifierFlags.contains(.command) else { return false }
            let safe = text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || ".,@-_".unicodeScalars.contains($0) }
            guard !safe.isEmpty else { return false }
            raw("input text '\(String(String.UnicodeScalarView(safe)))'")
        }
        return true
    }
}

/// The trackpad area. Click to capture the pointer; Esc releases it.
struct TrackpadSurface: NSViewRepresentable {
    @ObservedObject var m: Monitor
    @Binding var captured: Bool

    func makeNSView(context: Context) -> PadView {
        let view = PadView()
        view.interpreter = TrackpadInterpreter(send: { [weak m] key, count, long in m?.remote.enqueue(key, count: count, long: long) },
                                               raw: { [weak m] cmd in Task { await m?.remote.raw(cmd) } })
        view.onCapture = { captured = $0 }
        return view
    }
    func updateNSView(_ view: PadView, context: Context) {
        view.onCapture = { captured = $0 }
        if !captured && view.capturing { view.release() }
    }
    static func dismantleNSView(_ view: PadView, coordinator: ()) { view.release() }

    final class PadView: NSView {
        var interpreter: TrackpadInterpreter?
        var onCapture: ((Bool) -> Void)?
        private(set) var capturing = false
        private var downAt: Date?
        private var longTimer: Timer?
        private var longFired = false
        private var monitor: Any?

        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
        }

        func capture() {
            guard !capturing else { return }
            capturing = true
            window?.makeFirstResponder(self)
            NSCursor.hide()
            CGAssociateMouseAndMouseCursorPosition(0)
            interpreter?.reset()
            onCapture?(true)
            // Clicks outside the window or switching apps release the pointer.
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
                guard let self, self.capturing else { return event }
                if event.keyCode == 53 { self.release(); return nil }
                return self.interpreter?.key(event) == true ? nil : event
            }
            NotificationCenter.default.addObserver(self, selector: #selector(resign), name: NSApplication.didResignActiveNotification, object: nil)
        }
        @objc func resign() { release() }
        func release() {
            guard capturing else { return }
            capturing = false
            CGAssociateMouseAndMouseCursorPosition(1)
            NSCursor.unhide()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self)
            onCapture?(false)
        }

        override func mouseMoved(with event: NSEvent) {
            guard capturing else { return }
            interpreter?.move(dx: event.deltaX, dy: event.deltaY)
        }
        override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseDown(with event: NSEvent) {
            guard capturing else { capture(); return }
            if event.clickCount == 2 { return }
            downAt = Date(); longFired = false
            longTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.longFired = true
                    self.interpreter?.send(.ok, 1, true)
                }
            }
        }
        override func mouseUp(with event: NSEvent) {
            longTimer?.invalidate(); longTimer = nil
            guard capturing, downAt != nil else { return }
            downAt = nil
            if !longFired { interpreter?.send(.ok, 1, false) }
        }
        override func rightMouseDown(with event: NSEvent) { if capturing { interpreter?.send(.back, 1, false) } else { capture() } }
        override func otherMouseDown(with event: NSEvent) { if capturing { interpreter?.send(.home, 1, false) } }
        override func scrollWheel(with event: NSEvent) {
            guard capturing || event.hasPreciseScrollingDeltas else { return }
            let fy = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
            interpreter?.scroll(dx: event.isDirectionInvertedFromDevice ? -event.scrollingDeltaX : event.scrollingDeltaX, fingersUp: -fy, precise: event.hasPreciseScrollingDeltas)
        }
        override func magnify(with event: NSEvent) { interpreter?.magnify(event.magnification) }
        override func rotate(with event: NSEvent) { interpreter?.rotate(CGFloat(event.rotation)) }
        override func smartMagnify(with event: NSEvent) { if interpreter?.settings.doubleTapHome == true { interpreter?.send(.home, 1, false) } }
        override func swipe(with event: NSEvent) {
            if event.deltaX != 0 { interpreter?.send(.back, 1, false) } else if event.deltaY != 0 { interpreter?.send(.home, 1, false) }
        }
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { release(); return }
            if interpreter?.key(event) != true { super.keyDown(with: event) }
        }
    }
}
