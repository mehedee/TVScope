import Foundation
import Darwin

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Bridge {
    /// The ADB bundled inside TVScope.app wins; developer installs are a fallback for `swift run`.
    static var binary: String? {
        if let tool = Bundle.main.url(forAuxiliaryExecutable: "adb"), FileManager.default.isExecutableFile(atPath: tool.path) { return tool.path }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/opt/homebrew/bin/adb", "/opt/homebrew/share/android-commandlinetools/platform-tools/adb",
                home + "/Library/Android/sdk/platform-tools/adb", "/usr/local/bin/adb",
                "/usr/local/share/android-commandlinetools/platform-tools/adb"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    }
    static var bundled: Bool { binary?.contains(".app/Contents/") == true }

    static func endpoint(_ text: String) -> String? {
        let parts = text.components(separatedBy: ":")
        guard parts.count <= 2 else { return nil }
        let host = parts[0].components(separatedBy: ".")
        guard host.count == 4, host.allSatisfy({ UInt8($0).map(String.init) == $0 }) else { return nil }
        let port = parts.count == 2 ? parts[1] : "5555"
        guard let p = UInt16(port), p > 0, String(p) == port else { return nil }
        return parts[0] + ":" + port
    }

    static func run(_ args: [String], input: String? = nil, timeout seconds: Double = 18) async throws -> String {
        try await Task.detached(priority: .utility) {
            guard let binary else { throw Failure("ADB is missing from TVScope.app. Reinstall the app.") }
            let process = Process(), output = Pipe(), stdin = Pipe()
            process.executableURL = URL(fileURLWithPath: binary)
            process.arguments = args
            process.standardOutput = output
            process.standardError = output
            process.standardInput = stdin
            try process.run()
            let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: timeout)
            defer { timeout.cancel() }
            if let input { try stdin.fileHandleForWriting.write(contentsOf: Data((input + "\n").utf8)) }
            try stdin.fileHandleForWriting.close()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let result = String(decoding: data, as: UTF8.self)
            guard process.terminationStatus == 0 else {
                if result.contains("unauthorized") { throw Failure("Approve the debugging prompt on the TV, then retry.") }
                if result.contains("offline") || result.contains("not found") { throw Failure("TV offline. Check its power or network.") }
                if result.contains("Shell cannot change component state") { throw Failure("Android refused: a system app turned this app off, so only the TV's own settings can enable it. Use App info on the TV.") }
                if result.localizedCaseInsensitiveContains("denied") { throw Failure("Android denied this request.") }
                if process.terminationReason == .uncaughtSignal { throw Failure("The TV took too long to answer.") }
                throw Failure("The TV rejected the request. Check the connection and try again.")
            }
            return result
        }.value
    }

    /// Binary-safe variant for screenshots.
    static func runData(_ args: [String], timeout seconds: Double = 30) async throws -> Data {
        try await Task.detached(priority: .utility) {
            guard let binary else { throw Failure("ADB is missing from TVScope.app. Reinstall the app.") }
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: binary)
            process.arguments = args
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: timeout)
            defer { timeout.cancel() }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw Failure("The TV didn't return a screen capture.") }
            return data
        }.value
    }

    let target: String
    func shell(_ cmd: String) async throws -> String {
        try await Self.run(["-t", target, "shell", cmd])
    }

    // Batch related reads. Only selected fields leave the device.
    static let fast = """
    echo @cpu; grep '^cpu' /proc/stat
    echo @uptime; cat /proc/uptime
    echo @load; cat /proc/loadavg
    echo @ram; head -17 /proc/meminfo
    echo @net; grep -E 'wlan0:|eth0:' /proc/net/dev
    echo @clock; cat /sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq 2>/dev/null || true
    \(wifi)
    echo @wifi; echo "$W" | grep -oE '(RSSI|Link speed|Tx Link speed|Frequency|Supplicant state|Wi-Fi standard): [^,]+'
    echo @power; dumpsys power | grep -E 'mWakefulness=|Wake Locks: size=|mScreenOffTimeoutSetting='
    echo @vmstat; grep -E '^(pswpin|pswpout) ' /proc/vmstat
    """
    /// Android 11+ has `cmd wifi status`; Android 9/10 report the same fields in `dumpsys wifi`.
    static let wifi = #"W=$(cmd wifi status 2>/dev/null); case "$W" in *RSSI*) ;; *) W=$(dumpsys wifi | grep -m1 'mWifiInfo');; esac"#
    static let tasks = """
    echo @ps; ps -A -o PID,UID,RSS,NI,STAT,NAME
    echo @top; top -b -n 1 -m 60 -o PID,%CPU,RES,S,NAME -s 2
    echo @blocked; ps -A -T -o S,NAME | awk '$1=="D"{print $2}'
    echo @front; dumpsys activity activities | grep 'mResumedActivity:' | head -1 | awk '{print $4}' | cut -d/ -f1
    echo @media; dumpsys media_session | grep -E '^ *(package=|active=|state=PlaybackState|metadata:)'
    echo @volume; dumpsys audio | grep -A9 '^- STREAM_MUSIC:' | grep -E '^ *(Muted|Max|streamVolume):'
    echo @user; pm list packages -3 -U --user 0
    echo @cached; for uid in $(pm list packages -3 -U --user 0 | cut -d: -f3 | head -60); do echo "$uid $(cmd activity get-uid-state "$uid")"; done
    echo @ime; settings get secure default_input_method | cut -d/ -f1
    echo @home; cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME | tail -1
    """
    static let detail = """
    echo @pss; dumpsys meminfo --oom | awk '/Total PSS by OOM adjustment:/{on=1;next} /^Total PSS by category:/{on=0} on&&/K: /'
    \(wifi)
    echo @ssid; echo "$W" | sed -n 's/.*SSID: "\\(.*\\)", BSSID:.*/\\1/p' | head -1
    echo @wake; echo "$W" | grep -oE 'MAC: [0-9a-fA-F:]+' | head -1 | cut -d' ' -f2
    echo @wifistats; cmd wifi status 2>/dev/null | grep -E '^(successful|retried|lost)(Tx|Rx)Packets: '
    echo @route; ip route | grep -E '^default|src' | head -3
    echo @input; dumpsys input | grep -E '^    [0-9]+: |Classes:|BatteryLevel|IsExternal:|Bus=0x0005'
    echo @bt; dumpsys bluetooth_manager | awk '/Bonded devices:/{seen=1;b=1;next} b&&NF==0{b=0} b&&NF{n++} /^  (enabled:|state:|ConnectionState:|MaxConnectedAudioDevices:|mActiveDevice:|time since enabled:)|^Profile:|Bluetooth crashed|^    (SBC|AAC|aptX|LDAC):/{if($1=="mActiveDevice:")print "A2DP active:",($2=="null"?"No":"Yes");else print} END{if(seen)print "Bonded:",n+0}'
    echo @audio; dumpsys audio | grep -A9 '^- STREAM_MUSIC:' | grep -E 'Muted:|Devices:'
    echo @thermal; dumpsys thermalservice | grep -E 'HAL Ready:|Thermal Status:|Temperature[{]'
    echo @disk; df -k /data | tail -1
    echo @hdmi; dumpsys hdmi_control | grep -E 'port_id:|mArcEstablished:|mSystemAudioActivated:|mCecVersion:'
    echo @display; dumpsys display | grep 'DisplayDeviceInfo{' | head -1 | grep -oE 'fps=[0-9.]+|mSupportedHdrTypes=\\[[0-9, ]*\\]|state [A-Z]+'
    echo @wm; wm size; wm density
    echo @options; \(Option.reads)
    echo @usb; dumpsys usb | grep num_connects | head -1
    echo @eventclock; date '+%m-%d %H:%M:%S'; logcat -b events -d | grep -m1 -oE '^[0-9]+-[0-9]+ [0-9:.]+'
    echo @events; { logcat -b events -d -s am_anr am_crash | tail -n 50; logcat -b events -d -s am_kill am_low_memory am_proc_start am_proc_died | tail -n 200; } | sort | awk -F, '/am_(anr|crash|kill|low_memory|proc_start|proc_died) *:/{split($1,a," ");k=a[6];sub(/:$/,"",k);r=(k=="am_crash"||k=="am_kill")?$5:"";sub(/\\]$/,"",r);n=(k=="am_proc_start")?$4:$3;print a[1],a[2],k,n,r}'
    echo @usage; dumpsys usagestats -c 2>/dev/null | awk '/In-memory daily/{on=1;next} /In-memory weekly/{exit} on&&/beginTime=/{print $1} on&&/ totalTimeUsed=[1-9]/{sub(/package=/,"",$1);sub(/totalTimeUsed=/,"",$2);print $1,$2}'
    echo @gfx; dumpsys gfxinfo com.sony.dtv.tvx | grep -E 'Total frames rendered:|Janky frames:|percentile:' | head -6
    """
    static let identity = """
    echo @id; for p in ro.boot.product.hardware.sku ro.product.model ro.product.manufacturer ro.soc.model ro.soc.manufacturer ro.product.board ro.build.version.release ro.build.version.sdk ro.build.version.security_patch ro.build.version.incremental ro.product.cpu.abilist ro.boot.bootreason; do echo "$p: $(getprop $p)"; done
    echo @kernel; uname -r
    echo @max; cat /sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq
    echo @cpupart; grep -m1 'CPU part' /proc/cpuinfo | awk '{print $NF}'
    echo @gpu; dumpsys SurfaceFlinger | grep 'GLES:' | head -1 | cut -c1-90
    echo @features; pm list features | grep -E 'bluetooth|usb|wifi|hdmi|ethernet|vulkan|sony|audio'
    echo @services; dumpsys -l
    echo @remotes; pm list packages --user 0 | grep -E 'remotestart|ipcontrol|atvremote|remotecontrol'
    """
    /// Application inventory: refreshed at connection and after every app action.
    static let inventory = """
    echo @packages; pm list packages -i --show-versioncode --user 0
    echo @all; pm list packages -u --user 0
    echo @system; pm list packages -s --user 0
    echo @disabled; pm list packages -d --user 0
    echo @launch; cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER | grep / | cut -d/ -f1
    echo @reason; for app in $(pm list packages -d --user 0 | cut -d: -f2 | grep -E '^[a-zA-Z0-9_.]+$' | head -40); do d=$(dumpsys package "$app"); echo "$app $(echo "$d" | grep -m1 'lastDisabledCaller:' | cut -d: -f2) $(echo "$d" | grep -m1 'User 0:' | grep -o ' enabled=[0-9]')"; done
    echo @sizes; dumpsys diskstats | grep -E '^(Package Names|App Sizes|App Data Sizes|Cache Sizes): '
    """
}

/// Finds ADB-enabled TVs: mDNS adverts first (what the TV announces), then a bounded scan of the Mac's /24 on port 5555.
enum Discovery {
    static func mdns() async -> [Nearby] {
        (try? await Bridge.run(["mdns", "services"], timeout: 6)).map(Nearby.parse) ?? []
    }

    /// The Mac's own private IPv4 addresses (en*, not loopback).
    static func localSubnets() -> [String] {
        var result = [String]()
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let addr = item.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  String(cString: item.pointee.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let ip = String(cString: host)
            let octets = ip.split(separator: ".")
            if octets.count == 4, ["10", "192", "172"].contains(String(octets[0])) {
                result.append(octets.prefix(3).joined(separator: "."))
            }
        }
        return Array(Set(result)).sorted()
    }

    static func open(_ host: String, port: UInt16 = 5555, timeoutMs: Int32 = 350) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return false }
        let rc = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        if rc == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var poller = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&poller, 1, timeoutMs) == 1 else { return false }
        var err: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
        return err == 0
    }

    /// Probes x.y.z.1–254 on port 5555, 48 at a time. Read-only: it opens and closes a TCP socket.
    static func scan() async -> [Nearby] {
        var found = [Nearby]()
        for subnet in localSubnets() {
            let hosts = (1...254).map { "\(subnet).\($0)" }
            for chunk in stride(from: 0, to: hosts.count, by: 48).map({ Array(hosts[$0..<min($0 + 48, hosts.count)]) }) {
                let hits = await withTaskGroup(of: String?.self) { group in
                    for host in chunk { group.addTask { open(host) ? host : nil } }
                    var hits = [String]()
                    for await hit in group { if let hit { hits.append(hit) } }
                    return hits
                }
                found += hits.map { Nearby(kind: "_adb._tcp", host: $0 + ":5555") }
            }
        }
        return found
    }
}
