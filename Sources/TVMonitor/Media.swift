import Foundation
import Network
import UniformTypeIdentifiers

/// How a link will be played on the TV.
enum MediaRoute: Equatable {
    case youtube(id: String, start: Int?)
    case cast(URL, type: String)
    case player(URL, type: String)
    case protected(service: String)
    case webPage
    case invalid(String)

    var label: String {
        switch self {
        case .youtube: "YouTube app"
        case .cast: "Cast player"
        case .player: "TV's video player"
        case .protected(let s): "\(s) (protected)"
        case .webPage: "Web page"
        case .invalid: "Not playable"
        }
    }
}

enum PlayerPreference: String, CaseIterable, Identifiable {
    case automatic = "Automatic", cast = "Cast player", tvPlayer = "TV's video player"
    var id: String { rawValue }
}

enum MediaLinks {
    static let protectedHosts = ["netflix.com": "Netflix", "primevideo.com": "Prime Video", "amazon.": "Prime Video", "disneyplus.com": "Disney+",
                                 "hotstar.com": "Disney+ Hotstar", "hulu.com": "Hulu", "max.com": "Max", "hbomax.com": "Max", "tv.apple.com": "Apple TV",
                                 "spotify.com": "Spotify", "paramountplus.com": "Paramount+", "peacocktv.com": "Peacock", "chorki.com": "Chorki", "hoichoi.tv": "hoichoi"]

    /// YouTube video id (11 safe characters) and optional start time from watch, short, shorts, live and embed links.
    static func youtube(_ url: URL) -> (String, Int?)? {
        guard let host = url.host?.lowercased() else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        var id: String?
        if host == "youtu.be" { id = url.pathComponents.dropFirst().first }
        else if host.hasSuffix("youtube.com") {
            if url.path == "/watch" { id = items.first { $0.name == "v" }?.value }
            else if ["shorts", "live", "embed"].contains(url.pathComponents.dropFirst().first ?? "") { id = url.pathComponents.dropFirst(2).first }
        }
        guard let id, id.count == 11, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }), id.unicodeScalars.allSatisfy(\.isASCII) else { return nil }
        let t = items.first { $0.name == "t" || $0.name == "start" }?.value.flatMap { Int($0.trimmingCharacters(in: CharacterSet(charactersIn: "s"))) }
        return (id, t)
    }

    static func typeFromExtension(_ url: URL) -> String? {
        switch url.pathExtension.lowercased() {
        case "m3u8": "application/x-mpegURL"
        case "mpd": "application/dash+xml"
        case "mp4", "m4v": "video/mp4"
        case "webm": "video/webm"
        case "mkv": "video/x-matroska"
        case "mov": "video/quicktime"
        case "ts": "video/mp2t"
        case "mp3": "audio/mpeg"
        case "m4a", "aac": "audio/mp4"
        case "flac": "audio/flac"
        case "wav": "audio/wav"
        case "ogg", "opus": "audio/ogg"
        case "jpg", "jpeg": "image/jpeg"
        case "png": "image/png"
        case "gif": "image/gif"
        case "webp": "image/webp"
        default: nil
        }
    }

    /// Decides the route from the URL and its content type. Pure, so it is unit-tested.
    static func route(_ text: String, contentType: String?, preference: PlayerPreference, castAvailable: Bool) -> MediaRoute {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil else {
            return .invalid("Paste a link that starts with http:// or https://.")
        }
        if let (id, start) = youtube(url) { return .youtube(id: id, start: start) }
        let host = url.host!.lowercased()
        if let service = protectedHosts.first(where: { host.contains($0.key) })?.value { return .protected(service: service) }
        let type = (contentType?.split(separator: ";").first.map { String($0).trimmingCharacters(in: .whitespaces).lowercased() }).flatMap { $0.isEmpty || $0 == "application/octet-stream" || $0 == "binary/octet-stream" ? nil : $0 } ?? typeFromExtension(url)
        guard let type else { return .invalid("This link didn't look like a video, audio file or picture.") }
        if type.hasPrefix("text/html") { return .webPage }
        let hls = type.lowercased().contains("mpegurl")
        guard hls || type.hasPrefix("video/") || type.hasPrefix("audio/") || type.hasPrefix("image/") || type.contains("dash") else {
            return .invalid("The TV can't play \(type) links.")
        }
        // HLS has no handler in many TV players, so it always goes to Cast.
        if hls { return castAvailable ? .cast(url, type: "application/x-mpegURL") : .invalid("This is a live stream (HLS). It needs Chromecast built-in on the TV.") }
        switch preference {
        case .cast where castAvailable: return .cast(url, type: type)
        case .tvPlayer: return .player(url, type: type)
        case .automatic where castAvailable && !type.contains("dash"): return .cast(url, type: type)
        default: return .player(url, type: type)
        }
    }

    /// A URL that is safe inside single quotes in the TV's shell: no quotes, spaces or control characters.
    static func shellSafe(_ url: URL) -> String? {
        var text = url.absoluteString
        for (from, to) in ["'": "%27", " ": "%20", "\"": "%22", "`": "%60", "\\": "%5C"] { text = text.replacingOccurrences(of: from, with: to) }
        guard text.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 32 && $0.value < 127 }) else { return nil }
        return "'" + text + "'"
    }
    /// MIME types for `am start -t` are restricted to letters, digits and a few separators.
    static func shellType(_ type: String) -> String {
        let t = type.filter { $0.isLetter || $0.isNumber || "/.+-*".contains($0) }
        return t.contains("/") ? t : "video/*"
    }
}

/// Plays links and local files on one TV and keeps a short list of recent links.
@MainActor final class MediaController: ObservableObject {
    weak var monitor: Monitor?
    @Published var status = ""
    @Published var route: MediaRoute?
    @Published var cast: CastSession?
    @Published var serving: String?
    @Published var recent: [String] = UserDefaults.standard.stringArray(forKey: "recentLinks") ?? []
    private var server: LocalFileServer?

    init(monitor: Monitor) { self.monitor = monitor }

    var preference: PlayerPreference { PlayerPreference(rawValue: UserDefaults.standard.string(forKey: "playerPreference") ?? "") ?? .automatic }

    private func castAvailable(_ host: String) async -> Bool {
        await Task.detached { Discovery.open(host, port: 8009, timeoutMs: 600) }.value
    }

    /// Asks the server for status and content type without downloading the body. Nil when HEAD isn't answered.
    static func sniff(_ url: URL) async -> (status: Int, type: String?)? {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.httpMethod = "HEAD"
        guard let response = try? await URLSession.shared.data(for: request).1 as? HTTPURLResponse else { return nil }
        return (response.statusCode, response.value(forHTTPHeaderField: "Content-Type"))
    }

    func play(_ text: String) async {
        guard let m = monitor, m.online, let host = m.host else { status = "Connect to the TV first."; return }
        status = "Checking the link…"
        let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
        let isYouTube = url.flatMap(MediaLinks.youtube) != nil
        var type: String?
        if let url, !isYouTube, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let head = await Self.sniff(url) {
            // 405/501: the server doesn't support HEAD; judge by the extension instead.
            if [401, 403, 404, 410, 451].contains(head.status) {
                route = .invalid("refused")
                status = "The site refused the link (HTTP \(head.status)). It may have expired, be region-locked or need a sign-in."
                return
            }
            if (200..<400).contains(head.status) { type = head.type }
        }
        let route = MediaLinks.route(text, contentType: type, preference: preference, castAvailable: await castAvailable(host))
        self.route = route
        await perform(route, title: url?.lastPathComponent ?? "Link")
        if case .invalid = route {} else if case .webPage = route {} else { remember(text) }
    }

    private func perform(_ route: MediaRoute, title: String) async {
        guard let m = monitor, let host = m.host else { return }
        switch route {
        case let .youtube(id, start):
            let link = "https://www.youtube.com/watch?v=\(id)" + (start.map { "&t=\($0)" } ?? "")
            await m.send("am start -a android.intent.action.VIEW -d '\(link)'", done: "Opening in YouTube on the TV.")
            status = m.notice
        case let .player(url, type):
            guard let safe = MediaLinks.shellSafe(url) else { status = "This link has characters the TV can't accept."; return }
            await m.send("am start -a android.intent.action.VIEW -d \(safe) -t '\(MediaLinks.shellType(type))'", done: "Playing on the TV's video player.")
            status = m.notice
        case let .cast(url, type):
            let session = cast ?? CastSession(host: host)
            cast = session
            do {
                status = "Starting the Cast player…"
                try await session.load(url, contentType: type, title: title)
                status = "Playing through Cast."
            } catch {
                status = error.localizedDescription
                if !type.lowercased().contains("mpegurl"), let safe = MediaLinks.shellSafe(url) {
                    await m.send("am start -a android.intent.action.VIEW -d \(safe) -t '\(MediaLinks.shellType(type))'", done: "Cast failed, opened the TV's video player instead.")
                    status = m.notice
                }
            }
        case .protected(let service):
            status = "\(service) protects its videos with DRM, so links can't be played directly. Open the \(service) app on the TV instead."
        case .webPage:
            status = "That's a web page, not a video file. Use a YouTube link or a direct link to a video (.mp4, .m3u8, .webm…)."
        case .invalid(let reason):
            status = reason
        }
    }

    /// Serves a Mac file to the TV over a temporary, token-protected port that only the TV can reach.
    func play(file: URL) async {
        guard let m = monitor, m.online, let host = m.host else { status = "Connect to the TV first."; return }
        guard let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? MediaLinks.typeFromExtension(file),
              type.hasPrefix("video/") || type.hasPrefix("audio/") || type.hasPrefix("image/") else {
            status = "Choose a video, audio file or picture."; return
        }
        guard let mac = Discovery.localAddress(near: host) else { status = "The Mac isn't on the TV's network."; return }
        stopServer()
        do {
            let server = try LocalFileServer(file: file, allowedHost: host, contentType: type)
            let port = try await server.start()
            self.server = server
            serving = file.lastPathComponent
            guard let url = URL(string: "http://\(mac):\(port)/\(server.token)/\(file.pathExtension.isEmpty ? "media" : "media.\(file.pathExtension.lowercased())")") else { return }
            let route: MediaRoute = await castAvailable(host) && preference != .tvPlayer ? .cast(url, type: type) : .player(url, type: type)
            self.route = route
            await perform(route, title: file.deletingPathExtension().lastPathComponent)
        } catch { status = error.localizedDescription; stopServer() }
    }

    func stopServer() { server?.stop(); server = nil; serving = nil }

    func control(_ action: String) async {
        do {
            switch action {
            case "play": if let c = cast { try await c.control("PLAY") } else { monitor?.press(.play) }
            case "pause": if let c = cast { try await c.control("PAUSE") } else { monitor?.press(.pause) }
            case "back10": if let c = cast { try await c.control("SEEK", extra: ["currentTime": max(c.position - 10, 0)]) } else { monitor?.press(.rewind) }
            case "fwd30": if let c = cast { try await c.control("SEEK", extra: ["currentTime": c.position + 30]) } else { monitor?.press(.forward) }
            case "stop":
                if let c = cast { await c.stopApp(); cast = nil } else { monitor?.press(.back) }
                stopServer(); status = "Stopped."
            default: break
            }
        } catch { status = error.localizedDescription }
    }

    private func remember(_ link: String) {
        recent.removeAll { $0 == link }
        recent.insert(link, at: 0)
        recent = Array(recent.prefix(8))
        UserDefaults.standard.set(recent, forKey: "recentLinks")
    }
    func clearRecent() { recent = []; UserDefaults.standard.removeObject(forKey: "recentLinks") }
}

extension Discovery {
    /// The Mac's address on the TV's /24 network, used for local file playback.
    static func localAddress(near tvHost: String) -> String? {
        let prefix = tvHost.split(separator: ".").prefix(3).joined(separator: ".") + "."
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let addr = item.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let ip = String(cString: host)
            if ip.hasPrefix(prefix) { return ip }
        }
        return nil
    }
}

/// A tiny HTTP/1.1 file server with Range support. Random port, random token path,
/// accepts only the TV's address, serves exactly one file, and stops when playback stops.
final class LocalFileServer: @unchecked Sendable {
    let file: URL
    let allowedHost: String
    let contentType: String
    let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "tv-monitor.fileserver")
    private let size: UInt64

    init(file: URL, allowedHost: String, contentType: String) throws {
        self.file = file; self.allowedHost = allowedHost; self.contentType = contentType
        size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.uint64Value ?? 0
        guard size > 0 else { throw Failure("The file is empty.") }
    }

    func start() async throws -> UInt16 {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        return try await withCheckedThrowingContinuation { cont in
            let once = Once()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: once.run { cont.resume(returning: listener.port?.rawValue ?? 0) }
                case .failed(let e): once.run { cont.resume(throwing: e) }
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() { listener?.cancel(); listener = nil }

    private func accept(_ connection: NWConnection) {
        guard case let .hostPort(host, _) = connection.endpoint, Self.hostString(host) == allowedHost else { connection.cancel(); return }
        connection.start(queue: queue)
        readRequest(connection, buffer: Data())
    }

    static func hostString(_ host: NWEndpoint.Host) -> String {
        switch host {
        case .ipv4(let a): return "\(a)".components(separatedBy: "%").first ?? ""
        case .ipv6(let a): let s = "\(a)"; return s.hasPrefix("::ffff:") ? String(s.dropFirst(7)) : s
        case .name(let n, _): return n
        @unknown default: return ""
        }
    }

    private func readRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, done, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer += data }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                self.respond(connection, head: head)
            } else if error == nil, !done, buffer.count < 16384 {
                self.readRequest(connection, buffer: buffer)
            } else { connection.cancel() }
        }
    }

    /// Parses "bytes=a-b", "bytes=a-" and "bytes=-n" against the file size.
    static func range(_ header: String?, size: UInt64) -> ClosedRange<UInt64>? {
        guard let header, header.lowercased().hasPrefix("bytes="), size > 0 else { return nil }
        let spec = header.dropFirst(6).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 else { return nil }
        if parts[0].isEmpty, let n = UInt64(parts[1]), n > 0 { return (size - min(n, size))...(size - 1) }
        guard let start = UInt64(parts[0]), start < size else { return nil }
        let end = UInt64(parts[1]).map { min($0, size - 1) } ?? size - 1
        return start <= end ? start...end : nil
    }

    private func respond(_ connection: NWConnection, head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let request = lines.first?.split(separator: " ") ?? []
        guard request.count >= 2, ["GET", "HEAD"].contains(String(request[0])), request[1].hasPrefix("/\(token)/") else {
            send(connection, "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", body: nil); return
        }
        let rangeHeader = lines.first { $0.lowercased().hasPrefix("range:") }.map { String($0.dropFirst(6)).trimmingCharacters(in: .whitespaces) }
        let range = Self.range(rangeHeader, size: size)
        if rangeHeader != nil, range == nil {
            send(connection, "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(size)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", body: nil); return
        }
        let span = range ?? 0...(size - 1)
        var header = range == nil ? "HTTP/1.1 200 OK\r\n" : "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes \(span.lowerBound)-\(span.upperBound)/\(size)\r\n"
        header += "Content-Type: \(contentType)\r\nContent-Length: \(span.upperBound - span.lowerBound + 1)\r\nAccept-Ranges: bytes\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
        send(connection, header, body: request[0] == "HEAD" ? nil : span)
    }

    private func send(_ connection: NWConnection, _ header: String, body: ClosedRange<UInt64>?) {
        connection.send(content: Data(header.utf8), completion: .contentProcessed { [weak self] error in
            guard error == nil, let self, let body, let handle = try? FileHandle(forReadingFrom: self.file) else { connection.cancel(); return }
            try? handle.seek(toOffset: body.lowerBound)
            self.stream(connection, handle, remaining: body.upperBound - body.lowerBound + 1)
        })
    }

    private func stream(_ connection: NWConnection, _ handle: FileHandle, remaining: UInt64) {
        guard remaining > 0, let chunk = try? handle.read(upToCount: Int(min(remaining, 512 * 1024))), !chunk.isEmpty else {
            try? handle.close(); connection.cancel(); return
        }
        connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
            guard error == nil else { try? handle.close(); connection.cancel(); return }
            self?.stream(connection, handle, remaining: remaining - UInt64(chunk.count))
        })
    }
}
