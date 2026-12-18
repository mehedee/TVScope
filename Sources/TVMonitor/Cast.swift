import Foundation
import Network

/// A minimal Cast v2 sender for the Default Media Receiver: launch, load, play/pause/seek/stop, volume.
/// It only connects to the selected TV's address, never to other Cast devices on the network.
@MainActor final class CastSession: ObservableObject {
    static let receiverApp = "CC1AD845"
    enum NS {
        static let connection = "urn:x-cast:com.google.cast.tp.connection"
        static let heartbeat = "urn:x-cast:com.google.cast.tp.heartbeat"
        static let receiver = "urn:x-cast:com.google.cast.receiver"
        static let media = "urn:x-cast:com.google.cast.media"
    }

    let host: String
    @Published private(set) var state = "Idle"
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double?
    @Published private(set) var title: String?
    private var link: FramedConnection?
    private var transport: String?
    private var mediaSession: Int?
    private var request = Int.random(in: 1000...900_000)
    private var reader: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?
    private var waiters = [Int: CheckedContinuation<[String: Any], Error>]()
    private let source = "sender-tvm"

    init(host: String) { self.host = host }

    nonisolated static func encode(source: String, destination: String, namespace: String, payload: String) -> Data {
        var p = Proto()
        p.int(1, 0); p.string(2, source); p.string(3, destination); p.string(4, namespace); p.int(5, 0); p.string(6, payload)
        return p.data
    }
    nonisolated static func decode(_ frame: Data) -> (source: String, namespace: String, payload: [String: Any])? {
        guard let ns = Proto.bytesField(frame, 4).map({ String(decoding: $0, as: UTF8.self) }),
              let body = Proto.bytesField(frame, 6),
              let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return nil }
        return (Proto.bytesField(frame, 2).map { String(decoding: $0, as: UTF8.self) } ?? "", ns, json)
    }

    private func send(_ ns: String, _ payload: [String: Any], to destination: String = "receiver-0") async throws {
        guard let link else { throw Failure("Cast isn't connected.") }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        try await link.send(Self.encode(source: source, destination: destination, namespace: ns, payload: json))
    }
    private func ask(_ ns: String, _ payload: [String: Any], to destination: String = "receiver-0", timeout: Double = 12) async throws -> [String: Any] {
        request += 1
        let id = request
        var body = payload; body["requestId"] = id
        try await send(ns, body, to: destination)
        return try await withCheckedThrowingContinuation { cont in
            waiters[id] = cont
            Task { try? await Task.sleep(for: .seconds(timeout)); self.waiters.removeValue(forKey: id)?.resume(throwing: Failure("The TV didn't answer the Cast request.")) }
        }
    }

    func connect() async throws {
        if link != nil { return }
        let link = FramedConnection(host: host, port: 8009, identity: nil, framing: .bigEndian32)
        try await link.open()
        self.link = link
        try await send(NS.connection, ["type": "CONNECT"])
        reader = Task { [weak self] in
            while let self, let link = self.link {
                guard let frame = try? await link.receive() else { self.disconnected(); return }
                await self.handle(frame)
            }
        }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                try? await self?.send(NS.heartbeat, ["type": "PING"])
            }
        }
    }

    private func disconnected() {
        link = nil; transport = nil; mediaSession = nil; state = "Idle"
        for w in waiters.values { w.resume(throwing: Failure("Cast connection closed.")) }
        waiters.removeAll()
    }

    private func handle(_ frame: Data) async {
        guard let message = Self.decode(frame) else { return }
        if ProcessInfo.processInfo.environment["TVM_CAST_DEBUG"] == "1", message.namespace != NS.heartbeat {
            print("CAST<", message.namespace.components(separatedBy: ".").last ?? "", String(decoding: (try? JSONSerialization.data(withJSONObject: message.payload)) ?? Data(), as: UTF8.self).prefix(600))
        }
        let type = message.payload["type"] as? String ?? ""
        if message.namespace == NS.heartbeat, type == "PING" { try? await send(NS.heartbeat, ["type": "PONG"], to: message.source); return }
        if type == "MEDIA_STATUS", let status = (message.payload["status"] as? [[String: Any]])?.first {
            mediaSession = status["mediaSessionId"] as? Int ?? mediaSession
            state = (status["playerState"] as? String).map { $0.capitalized } ?? state
            position = status["currentTime"] as? Double ?? position
            if let media = status["media"] as? [String: Any] { duration = media["duration"] as? Double ?? duration }
            if (status["idleReason"] as? String) == "FINISHED" { state = "Finished" }
        }
        if type == "LOAD_FAILED" { state = "The TV couldn't load this media" }
        if let id = message.payload["requestId"] as? Int, let waiter = waiters.removeValue(forKey: id) { waiter.resume(returning: message.payload) }
    }

    /// Launches the Default Media Receiver and loads the URL.
    func load(_ url: URL, contentType: String, title: String) async throws {
        try await connect()
        if transport == nil {
            var status = try await ask(NS.receiver, ["type": "LAUNCH", "appId": Self.receiverApp], timeout: 20)
            if status["type"] as? String == "LAUNCH_ERROR" {
                // The previous receiver may still be closing; try once more.
                try await Task.sleep(for: .seconds(2))
                status = try await ask(NS.receiver, ["type": "LAUNCH", "appId": Self.receiverApp], timeout: 20)
            }
            let apps = (status["status"] as? [String: Any])?["applications"] as? [[String: Any]] ?? []
            guard let app = apps.first(where: { $0["appId"] as? String == Self.receiverApp }), let id = app["transportId"] as? String else {
                throw Failure("The TV didn't start its Cast player.")
            }
            transport = id
            try await send(NS.connection, ["type": "CONNECT"], to: id)
        }
        guard let transport else { return }
        self.title = title
        let stream = contentType.lowercased().contains("mpegurl") ? "LIVE" : "BUFFERED"
        let reply = try await ask(NS.media, ["type": "LOAD", "autoplay": true, "currentTime": 0,
                                             "media": ["contentId": url.absoluteString, "contentType": contentType, "streamType": stream,
                                                       "metadata": ["metadataType": 0, "title": title]]], to: transport, timeout: 25)
        if (reply["type"] as? String) != "MEDIA_STATUS" { throw Failure("The TV couldn't play this link (\(reply["type"] as? String ?? "no answer")).") }
        // LOAD is answered while loading; wait briefly for the outcome so failures are reported.
        for _ in 0..<60 where state == "Idle" || state == "Loading" || state == "Buffering" { try await Task.sleep(for: .milliseconds(250)) }
        if state.hasPrefix("The TV couldn't") { throw Failure("The TV's Cast player couldn't load this media. The server may block streaming, or the format isn't supported.") }
    }

    func control(_ type: String, extra: [String: Any] = [:]) async throws {
        guard let transport, let mediaSession else { throw Failure("Nothing is playing through Cast.") }
        var body = extra; body["type"] = type; body["mediaSessionId"] = mediaSession
        _ = try await ask(NS.media, body, to: transport)
    }
    func setVolume(_ level: Double) async throws { _ = try await ask(NS.receiver, ["type": "SET_VOLUME", "volume": ["level": min(max(level, 0), 1)]]) }
    func stopApp() async {
        if let transport { try? await send(NS.receiver, ["type": "STOP", "sessionId": transport, "requestId": request + 1]) }
        close()
    }
    func close() {
        reader?.cancel(); heartbeat?.cancel()
        link?.close(); disconnected()
    }
}
