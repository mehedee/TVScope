import Foundation
import Network
import Security
import CryptoKit

// MARK: - Minimal protobuf

/// Just enough protobuf for the Google TV Remote and Cast messages: varints, length-delimited fields.
struct Proto {
    private(set) var data = Data()
    static func varint(_ value: UInt64) -> Data {
        var v = value, out = Data()
        repeat {
            var byte = UInt8(v & 0x7f); v >>= 7
            if v != 0 { byte |= 0x80 }
            out.append(byte)
        } while v != 0
        return out
    }
    mutating func int(_ field: Int, _ value: Int) { data += Self.varint(UInt64(field << 3)); data += Self.varint(UInt64(bitPattern: Int64(value))) }
    mutating func bytes(_ field: Int, _ value: Data) { data += Self.varint(UInt64(field << 3 | 2)); data += Self.varint(UInt64(value.count)); data += value }
    mutating func string(_ field: Int, _ value: String) { bytes(field, Data(value.utf8)) }
    mutating func message(_ field: Int, _ build: (inout Proto) -> Void) { var inner = Proto(); build(&inner); bytes(field, inner.data) }

    /// Reads a varint at `index`, advancing it. Returns nil when the data ends early.
    static func readVarint(_ data: Data, _ index: inout Int) -> UInt64? {
        var result: UInt64 = 0, shift: UInt64 = 0
        while index < data.endIndex {
            let byte = data[index]; index += 1
            result |= UInt64(byte & 0x7f) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
            if shift > 63 { return nil }
        }
        return nil
    }

    enum Value: Equatable { case int(UInt64), bytes(Data) }
    /// Decodes the top level of a message into (field, value) pairs. Unknown wire types stop decoding.
    static func decode(_ data: Data) -> [(Int, Value)] {
        var out = [(Int, Value)](), i = data.startIndex
        while i < data.endIndex, let key = readVarint(data, &i) {
            let field = Int(key >> 3)
            switch key & 7 {
            case 0: guard let v = readVarint(data, &i) else { return out }; out.append((field, .int(v)))
            case 2:
                guard let n = readVarint(data, &i), i + Int(n) <= data.endIndex else { return out }
                out.append((field, .bytes(data.subdata(in: i..<i + Int(n))))); i += Int(n)
            case 1: i += 8
            case 5: i += 4
            default: return out
            }
        }
        return out
    }
    static func field(_ data: Data, _ number: Int) -> Value? { decode(data).first { $0.0 == number }?.1 }
    static func intField(_ data: Data, _ number: Int) -> Int? { if case let .int(v)? = field(data, number) { return Int(truncatingIfNeeded: v) }; return nil }
    static func bytesField(_ data: Data, _ number: Int) -> Data? { if case let .bytes(v)? = field(data, number) { return v }; return nil }
}

// MARK: - TLS framed connection

/// A TLS connection that sends and receives length-prefixed frames (varint or 4-byte big-endian).
final class FramedConnection: @unchecked Sendable {
    enum Framing { case varint, bigEndian32 }
    let connection: NWConnection
    let framing: Framing
    private var buffer = Data()
    private(set) var peerKey: SecKey?
    private let queue = DispatchQueue(label: "tvscope.framed")

    init(host: String, port: UInt16, identity: SecIdentity?, framing: Framing) {
        self.framing = framing
        let tls = NWProtocolTLS.Options()
        let sec = tls.securityProtocolOptions
        if let identity, let id = sec_identity_create(identity) { sec_protocol_options_set_local_identity(sec, id) }
        // TVs use self-signed certificates. Pairing binds the TV's key into the shared secret instead.
        var captured: SecKey?
        sec_protocol_options_set_verify_block(sec, { _, trust, complete in
            let ref = sec_trust_copy_ref(trust).takeRetainedValue()
            if let chain = SecTrustCopyCertificateChain(ref) as? [SecCertificate], let leaf = chain.first { captured = SecCertificateCopyKey(leaf) }
            complete(true)
        }, DispatchQueue(label: "tvscope.verify"))
        let params = NWParameters(tls: tls)
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: params)
        keyGetter = { captured }
    }
    private var keyGetter: () -> SecKey? = { nil }

    func open(timeout: Double = 6) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let once = Once()
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready: self?.peerKey = self?.keyGetter(); once.run { cont.resume() }
                case .failed(let e), .waiting(let e): once.run { cont.resume(throwing: Failure("The TV refused the secure connection (\(e.localizedDescription)).")) }
                case .cancelled: once.run { cont.resume(throwing: Failure("Connection closed.")) }
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { once.run { cont.resume(throwing: Failure("The TV didn't answer on port \(self.connection.endpoint).")) } }
        }
    }

    func send(_ payload: Data) async throws {
        var frame = Data()
        switch framing {
        case .varint: frame = Proto.varint(UInt64(payload.count))
        case .bigEndian32: withUnsafeBytes(of: UInt32(payload.count).bigEndian) { frame.append(contentsOf: $0) }
        }
        frame += payload
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.send(content: frame, completion: .contentProcessed { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            })
        }
    }

    /// Returns the next complete frame.
    func receive() async throws -> Data {
        while true {
            if let frame = takeFrame() { return frame }
            let chunk: Data = try await withCheckedThrowingContinuation { cont in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, done, error in
                    if let error { cont.resume(throwing: error) }
                    else if let data, !data.isEmpty { cont.resume(returning: data) }
                    else if done { cont.resume(throwing: Failure("The TV closed the connection.")) }
                    else { cont.resume(returning: Data()) }
                }
            }
            buffer += chunk
        }
    }

    private func takeFrame() -> Data? {
        var i = buffer.startIndex
        let length: Int
        switch framing {
        case .varint:
            guard let n = Proto.readVarint(buffer, &i) else { return nil }
            length = Int(n)
        case .bigEndian32:
            guard buffer.count >= 4 else { return nil }
            length = buffer.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            i = buffer.startIndex + 4
        }
        guard buffer.endIndex - i >= length else { return nil }
        let frame = buffer.subdata(in: i..<i + length)
        buffer = Data(buffer[(i + length)...])
        return frame
    }

    func close() { connection.cancel() }
}

final class Once: @unchecked Sendable {
    private var done = false
    private let lock = NSLock()
    func run(_ body: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard !done else { return }
        done = true; body()
    }
}

// MARK: - Credential

/// The Mac's client certificate for the Google TV Remote protocol, kept in the login Keychain.
enum RemoteCredential {
    static let service = "TVScope Google TV Remote"
    struct Stored: Codable { var p12: Data; var password: String; var modulus: String }

    /// Falls back to the entry saved before the rename and copies it to the new name. The old entry stays, so the previous version keeps its pairing.
    static func load(service: String = service, old: String = OldName.keychainService) -> Stored? {
        if let stored = read(service) { return stored }
        guard let stored = read(old) else { return nil }
        try? save(stored, service: service)
        return stored
    }
    private static func query(_ service: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "client"]
    }
    private static func read(_ service: String) -> Stored? {
        var out: CFTypeRef?
        guard SecItemCopyMatching(query(service).merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }
    static func save(_ stored: Stored, service: String = service) throws {
        let data = try JSONEncoder().encode(stored)
        SecItemDelete(query(service) as CFDictionary)
        var add = query(service); add[kSecValueData as String] = data; add[kSecAttrLabel as String] = service
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure("Couldn't save the remote certificate to the Keychain (\(status)).") }
    }
    static func remove(service: String = service, old: String = OldName.keychainService, defaults: UserDefaults = .standard) {
        SecItemDelete(query(service) as CFDictionary)
        SecItemDelete(query(old) as CFDictionary)
        defaults.removeObject(forKey: "googlePaired")
    }

    /// Creates a self-signed RSA certificate with the system's openssl, once per Mac.
    static func create() throws -> Stored {
        if let existing = load() { return existing }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tvm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        let key = dir.appendingPathComponent("k.pem").path, cert = dir.appendingPathComponent("c.pem").path, p12 = dir.appendingPathComponent("c.p12").path
        let password = UUID().uuidString
        try openssl(["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", cert, "-days", "3650", "-subj", "/CN=TVScope/O=TVScope"])
        try openssl(["pkcs12", "-export", "-inkey", key, "-in", cert, "-out", p12, "-passout", "pass:" + password, "-name", "TVScope"])
        let modulus = try openssl(["x509", "-noout", "-modulus", "-in", cert]).replacingOccurrences(of: "Modulus=", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let stored = Stored(p12: try Data(contentsOf: URL(fileURLWithPath: p12)), password: password, modulus: modulus)
        try save(stored)
        return stored
    }

    @discardableResult private static func openssl(_ args: [String]) throws -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        p.arguments = args; p.standardOutput = out; p.standardError = Pipe()
        try p.run(); p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard p.terminationStatus == 0 else { throw Failure("Couldn't create the remote certificate (openssl \(args.first ?? "") failed).") }
        return text
    }

    static func identity(_ stored: Stored) throws -> SecIdentity {
        var options: [String: Any] = [kSecImportExportPassphrase as String: stored.password]
        if #available(macOS 15, *) { options[kSecImportToMemoryOnly as String] = true }
        var items: CFArray?
        let status = SecPKCS12Import(stored.p12 as CFData, options as CFDictionary, &items)
        guard status == errSecSuccess, let list = items as? [[String: Any]], let first = list.first, let identity = first[kSecImportItemIdentity as String] else {
            throw Failure("The saved remote certificate couldn't be opened (\(status)). Pair again.")
        }
        return identity as! SecIdentity
    }
}

/// RSA public key parts from a PKCS#1 RSAPublicKey (SEQUENCE { INTEGER n, INTEGER e }).
func rsaParts(_ der: Data) -> (modulus: Data, exponent: Data)? {
    var i = der.startIndex
    func length() -> Int? {
        guard i < der.endIndex else { return nil }
        let first = der[i]; i += 1
        if first & 0x80 == 0 { return Int(first) }
        let count = Int(first & 0x7f)
        guard count <= 4, i + count <= der.endIndex else { return nil }
        let value = der[i..<i + count].reduce(0) { $0 << 8 | Int($1) }
        i += count; return value
    }
    func integer() -> Data? {
        guard i < der.endIndex, der[i] == 0x02 else { return nil }
        i += 1
        guard let n = length(), i + n <= der.endIndex else { return nil }
        let value = der.subdata(in: i..<i + n); i += n
        return Data(value.drop { $0 == 0 })
    }
    guard i < der.endIndex, der[i] == 0x30 else { return nil }
    i += 1
    guard length() != nil, let n = integer(), let e = integer() else { return nil }
    return (n, e)
}

/// The pairing secret: SHA-256 over both public keys and the last four hex digits of the TV's code.
/// The first byte of the hash must equal the code's first two hex digits, which catches typos before sending.
func pairingSecret(clientModulus: Data, clientExponent: Data, serverModulus: Data, serverExponent: Data, code: String) -> Data? {
    let code = code.uppercased()
    guard code.count == 6, let check = UInt8(code.prefix(2), radix: 16), let tail = hexData(String(code.suffix(4))) else { return nil }
    var h = SHA256()
    for part in [clientModulus, clientExponent, serverModulus, serverExponent, tail] { h.update(data: part) }
    let digest = Data(h.finalize())
    return digest.first == check ? digest : nil
}

func hexData(_ hex: String) -> Data? {
    var text = hex.filter { !$0.isWhitespace }
    if text.count % 2 == 1 { text = "0" + text }
    var out = Data(), index = text.startIndex
    while index < text.endIndex {
        let next = text.index(index, offsetBy: 2)
        guard let byte = UInt8(text[index..<next], radix: 16) else { return nil }
        out.append(byte); index = next
    }
    return out
}

// MARK: - Pairing (port 6467)

/// One pairing attempt: `start()` makes the TV show a code, `finish(code:)` sends the secret.
@MainActor final class GooglePairing {
    let host: String
    private var link: FramedConnection?
    private var stored: RemoteCredential.Stored?

    init(host: String) { self.host = host }

    private func message(_ build: (inout Proto) -> Void) -> Data {
        var p = Proto(); p.int(1, 2); p.int(2, 200); build(&p); return p.data
    }
    private func expectOK(_ data: Data, _ step: String) throws {
        guard Proto.intField(data, 2) ?? 200 == 200 else { throw Failure("The TV rejected pairing at \(step).") }
    }

    func start() async throws {
        let stored = try RemoteCredential.create()
        self.stored = stored
        let link = FramedConnection(host: host, port: 6467, identity: try RemoteCredential.identity(stored), framing: .varint)
        self.link = link
        try await link.open()
        try await link.send(message { $0.message(10) { $0.string(1, "atvremote"); $0.string(2, "TVScope") } })
        try expectOK(try await link.receive(), "the request")
        try await link.send(message { $0.message(20) { o in o.message(1) { $0.int(1, 3); $0.int(2, 6) }; o.int(3, 1) } })
        try expectOK(try await link.receive(), "options")
        try await link.send(message { $0.message(30) { c in c.message(1) { $0.int(1, 3); $0.int(2, 6) }; c.int(2, 1) } })
        try expectOK(try await link.receive(), "configuration")
    }

    func finish(code: String) async throws {
        guard let link, let stored, let server = link.peerKey,
              let serverDER = SecKeyCopyExternalRepresentation(server, nil) as Data?, let serverParts = rsaParts(serverDER),
              let clientModulus = hexData(stored.modulus) else { throw Failure("Pairing isn't ready. Start again.") }
        guard let secret = pairingSecret(clientModulus: Data(clientModulus.drop { $0 == 0 }), clientExponent: Data([1, 0, 1]),
                                         serverModulus: serverParts.modulus, serverExponent: serverParts.exponent, code: code) else {
            throw Failure("That code doesn't match. Check the six characters on the TV.")
        }
        try await link.send(message { $0.message(40) { $0.bytes(1, secret) } })
        try expectOK(try await link.receive(), "the code")
        link.close(); self.link = nil
        var paired = Set(UserDefaults.standard.stringArray(forKey: "googlePaired") ?? [])
        paired.insert(host); UserDefaults.standard.set(Array(paired), forKey: "googlePaired")
    }

    func cancel() { link?.close(); link = nil }
}

// MARK: - Remote session (port 6466)

@MainActor final class GoogleRemote: ObservableObject {
    let host: String
    @Published private(set) var ready = false
    @Published private(set) var screenOn: Bool?
    private var link: FramedConnection?
    private var reader: Task<Void, Never>?

    init(host: String) { self.host = host }

    static func isPaired(host: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: "googlePaired") ?? []).contains(host) && RemoteCredential.load() != nil
    }

    nonisolated static func configure() -> Data {
        var p = Proto()
        p.message(1) { c in
            c.int(1, 622)
            c.message(2) { $0.string(1, "TVScope"); $0.string(2, "Mac"); $0.int(3, 1); $0.string(4, "1"); $0.string(5, "atvremote"); $0.string(6, "1.0.0") }
        }
        return p.data
    }
    nonisolated static func keyInject(_ code: Int, direction: Int) -> Data {
        var p = Proto(); p.message(10) { $0.int(1, code); $0.int(2, direction) }; return p.data
    }

    func connect() async throws {
        guard let stored = RemoteCredential.load() else { throw Failure("Pair with the TV first.") }
        let link = FramedConnection(host: host, port: 6466, identity: try RemoteCredential.identity(stored), framing: .varint)
        try await link.open()
        self.link = link
        // Handshake: answer the TV's configure and set-active messages, then keep answering pings.
        let deadline = Date().addingTimeInterval(6)
        while !ready, Date() < deadline {
            let frame = try await link.receive()
            try await handle(frame)
        }
        guard ready else { link.close(); throw Failure("The TV didn't finish the remote handshake. Pair again.") }
        reader = Task { [weak self] in
            while let self, let link = self.link {
                guard let frame = try? await link.receive() else { self.ready = false; self.link = nil; return }
                try? await self.handle(frame)
            }
        }
    }

    private func handle(_ frame: Data) async throws {
        guard let link else { return }
        for (field, value) in Proto.decode(frame) {
            switch field {
            case 1: try await link.send(Self.configure())
            case 2:
                var p = Proto(); p.message(2) { $0.int(1, 622) }
                try await link.send(p.data); ready = true
            case 3: throw Failure("The TV reported a remote error.")
            case 8:
                var value1 = 0
                if case let .bytes(inner) = value { value1 = Proto.intField(inner, 1) ?? 0 }
                var p = Proto(); p.message(9) { $0.int(1, value1) }
                try await link.send(p.data)
            case 40:
                if case let .bytes(inner) = value { screenOn = (Proto.intField(inner, 1) ?? 0) != 0 }
            default: break
            }
        }
    }

    /// SHORT = 3; long press sends START_LONG (1), waits, then END_LONG (2).
    func press(_ code: Int, count: Int = 1, long: Bool = false) async throws {
        guard ready, let link else { throw Failure("Google TV Remote isn't connected.") }
        if long {
            try await link.send(Self.keyInject(code, direction: 1))
            try await Task.sleep(for: .milliseconds(650))
            try await link.send(Self.keyInject(code, direction: 2))
        } else {
            for _ in 0..<max(count, 1) { try await link.send(Self.keyInject(code, direction: 3)) }
        }
    }

    func close() { reader?.cancel(); reader = nil; link?.close(); link = nil; ready = false }
}
