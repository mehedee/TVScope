import SwiftUI
import Charts

struct InputDevice: Identifiable {
    var id: String { name }
    let name: String
    var classes = ""
    var external = false
    var battery: String?
    var friendly: String {
        switch name {
        case "mtkinp_ir_events": "Infrared remote receiver"
        case "mtkinp_pad_events": "TV buttons (on the panel)"
        case "virtual-search": "Voice search input"
        case "Mic Switch": "Microphone switch"
        case "Virtual": "Virtual keyboard (used by ADB)"
        default: name
        }
    }
    var symbol: String {
        if name.contains("ir_events") { return "av.remote" }
        if name.contains("pad_events") { return "button.horizontal.top.press" }
        if name.contains("search") || name.contains("Mic") { return "mic" }
        if external { return "dot.radiowaves.left.and.right" }
        return "keyboard"
    }
}

extension Report {
    var inputDevices: [InputDevice] {
        var list = [InputDevice]()
        for line in self["input"].lines {
            if let name = line.match(#"(?<=^[0-9]{1,3}: ).*"#), !name.contains("channelName"), !name.contains("Dispatcher") {
                list.append(InputDevice(name: name.clean.trimmingCharacters(in: CharacterSet(charactersIn: "', "))))
            } else if !list.isEmpty {
                if line.hasPrefix("Classes:") { list[list.count - 1].classes = String(line.dropFirst(8)).clean }
                if line.hasPrefix("IsExternal:") { list[list.count - 1].external = line.hasSuffix("true") }
                if line.contains("BatteryLevel") { list[list.count - 1].battery = line.components(separatedBy: ":").last?.clean }
            }
        }
        var seen = Set<String>()
        return list.filter { !$0.name.isEmpty && seen.insert($0.name).inserted }
    }
    var remoteSummary: String {
        let devices = inputDevices
        if devices.contains(where: { $0.external && $0.classes.contains("KEYBOARD") }) { return "Bluetooth remote connected" }
        if devices.contains(where: { $0.name.contains("ir_events") }) { return "Infrared remote ready" }
        return devices.isEmpty ? missing : "No remote detected"
    }
    var wifiStandard: String {
        ["1": "Wi-Fi (legacy)", "4": "Wi-Fi 4 (802.11n)", "5": "Wi-Fi 5 (802.11ac)", "6": "Wi-Fi 6 (802.11ax)", "7": "Wi-Fi 6E", "8": "Wi-Fi 7"][val("wifi", "Wi-Fi standard:")] ?? "Not reported"
    }
    var wifiState: String {
        switch val("wifi", "Supplicant state:") {
        case "COMPLETED": "Connected"
        case "DISCONNECTED": "Disconnected"
        case "SCANNING": "Searching"
        case "ASSOCIATING", "AUTHENTICATING", "4WAY_HANDSHAKE", "GROUP_HANDSHAKE": "Connecting"
        case missing: "Not reported"
        case let s: s.capitalized
        }
    }
    func wifiCounter(_ key: String) -> Double? { val("wifistats", key + ":").words.first.flatMap(Double.init) }
}

struct SignalBars: View {
    let rssi: Double?
    var body: some View {
        let level = rssi.map { $0 >= -55 ? 4 : $0 >= -65 ? 3 : $0 >= -75 ? 2 : 1 } ?? 0
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(1...4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2).fill(i <= level ? Tint.network : Color.secondary.opacity(0.25)).frame(width: 9, height: CGFloat(8 + i * 8))
            }
        }
    }
}

struct WiFiView: View {
    static func share(_ part: Double?, of sent: Double?) -> String {
        guard let part, let sent, sent + part > 0 else { return missing }
        let percent = part / (sent + part) * 100
        return part > 0 && percent < 0.01 ? "Under 0.01%" : fmt(percent, "%", percent < 1 ? 2 : 1)
    }
    @EnvironmentObject var m: Monitor
    @State var test: String?
    @State var testing = false
    var body: some View {
        let v = m.values, r = m.report
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 20) {
                    SignalBars(rssi: v["Wi-Fi"]).frame(width: 60)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.ssid == missing ? "Wi-Fi" : r.ssid).font(.title.bold())
                        HStack {
                            Pill(text: r.wifiState, color: r.wifiState == "Connected" ? Tint.good : r.wifiState == "Not reported" ? .secondary : Tint.warn)
                            Pill(text: r.signal + " signal", color: (v["Wi-Fi"] ?? -100) >= -65 ? Tint.good : Tint.warn, symbol: "wifi")
                            Pill(text: r.band, color: Tint.network, symbol: "antenna.radiowaves.left.and.right")
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(fmt(v["Wi-Fi"], " dBm", 0)).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                        Text("Signal strength · closer to 0 is better").font(.caption).foregroundStyle(.secondary)
                    }
                }.card()
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionTitle(title: "Connection")
                        Row(label: "Link speed", value: fmt(v["Link Mbps"], " Mbps", 0), note: "The router-to-TV radio rate; real throughput is usually about half.")
                        Row(label: "Wi-Fi generation", value: r.wifiStandard)
                        Row(label: "Band and channel", value: r.band)
                        Row(label: "TV address", value: m.tv?.address.components(separatedBy: ":").first ?? missing)
                        if r.band.hasPrefix("2.4") { Label("2.4 GHz is slower and more crowded. If your router offers 5 GHz, connect the TV to it for 4K streaming.", systemImage: "lightbulb").font(.callout).foregroundStyle(Tint.warn) }
                    }.card().frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 6) {
                        SectionTitle(title: "Reliability")
                        let sent = r.wifiCounter("successfulTxPackets"), resent = r.wifiCounter("retriedTxPackets"), lost = r.wifiCounter("lostTxPackets")
                        Row(label: "Resent", value: WiFiView.share(resent, of: sent), note: "Share of sends that were repeats. Some are normal; a high share means interference.")
                        Row(label: "Lost", value: WiFiView.share(lost, of: sent), note: resent == 0 && lost == 0 ? "This TV counts none at all, so its Wi-Fi driver may not report them." : nil)
                        Row(label: "Total received since boot", value: fmt(v["Received GiB"], " GB", 2))
                        Row(label: "Total sent since boot", value: fmt(v["Sent GiB"], " GB", 2))
                        TechnicalDetails(pairs: ["successfulTxPackets", "successfulRxPackets", "retriedTxPackets", "lostTxPackets"].map { ($0, fmt(r.wifiCounter($0), "", 0)) } + [("Frequency", r.val("wifi", "Frequency:"))])
                    }.card().frame(maxWidth: .infinity)
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "Traffic", subtitle: "Mbps · Wi-Fi and Ethernet combined, includes this monitor")
                    TrendChart(history: m.history, keys: [("Download", Tint.network), ("Upload", Tint.upload)], height: 140, unit: "")
                    HStack(spacing: 16) {
                        Label("Download " + fmt(v["Download"], " Mbps"), systemImage: "circle.fill").foregroundStyle(Tint.network)
                        Label("Upload " + fmt(v["Upload"], " Mbps"), systemImage: "circle.fill").foregroundStyle(Tint.upload)
                    }.font(.caption).labelStyle(DotLabel())
                }.card()
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "Signal history", subtitle: "dBm")
                    TrendChart(history: m.history, keys: [("Wi-Fi", Tint.network)], height: 120, unit: "")
                }.card()
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionTitle(title: "Internet quality test", subtitle: "the TV pings 1.1.1.1 ten times")
                        Button(testing ? "Testing…" : "Run test") {
                            testing = true
                            Task { test = await m.query("ping -c 10 -i 0.3 -W 2 1.1.1.1 | tail -2"); testing = false }
                        }.disabled(testing || !m.online)
                    }
                    if let test { PingResult(raw: test) }
                }.card()
            }.padding(.bottom, 20)
        }
    }
}

struct PingResult: View {
    let raw: String
    var body: some View {
        let loss = raw.match(#"[0-9.]+(?=% packet loss)"#).flatMap(Double.init)
        let rtt = raw.match(#"(?<= = )[0-9./]+"#)?.components(separatedBy: "/").compactMap(Double.init) ?? []
        if rtt.count == 4 {
            HStack(spacing: 30) {
                metric("Latency", fmt(rtt[1], " ms", 0), rtt[1] < 40 ? Tint.good : rtt[1] < 100 ? Tint.warn : Tint.bad)
                metric("Jitter", fmt(rtt[3], " ms", 1), rtt[3] < 10 ? Tint.good : Tint.warn)
                metric("Packet loss", fmt(loss, "%", 0), (loss ?? 100) == 0 ? Tint.good : Tint.bad)
                Text(verdict(rtt[1], rtt[3], loss ?? 100)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Label("The TV couldn't reach the internet test server.", systemImage: "xmark.octagon.fill").foregroundStyle(Tint.bad)
        }
    }
    func metric(_ t: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading) { Text(t).font(.caption).foregroundStyle(.secondary); Text(v).font(.title2.bold()).foregroundStyle(c).monospacedDigit() }
    }
    func verdict(_ avg: Double, _ jitter: Double, _ loss: Double) -> String {
        if loss > 2 { return "Packets are being lost. Expect buffering; check the router position or interference." }
        if avg > 100 || jitter > 30 { return "Slow responses. Streaming works but may take longer to start." }
        return "Great for 4K streaming."
    }
}

struct BluetoothView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let r = m.report
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EqualHeightRow {
                    StatTile(title: "Bluetooth", value: Explanation.value("state", r.val("bt", "state:")) == "ON" ? "On" : r.val("bt", "state:") == missing ? missing : Explanation.value("state", r.val("bt", "state:")).capitalized, caption: r.bluetoothState, symbol: "dot.radiowaves.left.and.right")
                    StatTile(title: "Paired devices", value: fmt(m.values["Bonded"], "", 0), caption: "Remembered by the TV; they may be switched off", symbol: "link")
                    StatTile(title: "Remote", value: r.remoteSummary, caption: "Battery level isn't reported by this TV over ADB", symbol: "av.remote")
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "Input devices", subtitle: "remotes, buttons and voice")
                    ForEach(r.inputDevices) { d in
                        HStack(spacing: 12) {
                            Image(systemName: d.symbol).frame(width: 30, height: 30).background(Tint.network.opacity(0.15), in: RoundedRectangle(cornerRadius: 8)).foregroundStyle(Tint.network)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(d.friendly).fontWeight(.medium)
                                Text(describe(d.classes) + (d.external ? " · external" : " · built in")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let b = d.battery { Pill(text: "Battery " + b, color: Tint.good, symbol: "battery.75") }
                        }
                        Divider()
                    }
                    if r.inputDevices.isEmpty { Text("Waiting for the detailed reading…").foregroundStyle(.secondary) }
                    HStack {
                        Button("Open remote settings on TV") { m.open(.remote) }
                        if !r["remotes"].isEmpty { Text("Network control: " + r["remotes"].lines.map { AppInfo.friendlyName($0.replacingOccurrences(of: "package:", with: "")) }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary) }
                    }
                }.card()
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: "Bluetooth audio")
                    Row(label: "Headphone audio playing", value: r.val("bt", "A2DP active:") == "Yes" ? "Yes" : "No")
                    Row(label: "Maximum audio devices", value: r.val("bt", "MaxConnectedAudioDevices:"))
                    DisclosureGroup("Audio codecs") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(["SBC", "AAC", "aptX", "aptX HD", "LDAC"], id: \.self) { codec in
                                let raw = r.val("bt", codec + ":")
                                if raw != missing { Row(label: codec, value: Explanation.value(codec, raw)) }
                            }
                            Text("Priority shows the TV's preference when a headset supports several codecs. Disabled codecs are never used.").font(.caption).foregroundStyle(.secondary)
                        }.padding(.top, 6)
                    }.font(.callout)
                    TechnicalDetails(pairs: r["bt"].lines.map { l in let p = l.split(separator: ":", maxSplits: 1); return (String(p.first ?? ""), p.count > 1 ? String(p[1]).clean : "") })
                }.card()
            }.padding(.bottom, 20)
        }
    }
    func describe(_ classes: String) -> String {
        var out = [String]()
        if classes.contains("DPAD") { out.append("navigation keys") }
        if classes.contains("ALPHAKEY") { out.append("full keyboard") }
        if classes.contains("GAMEPAD") { out.append("game buttons") }
        if classes.contains("SWITCH") { out.append("switch") }
        if classes.contains("VIRTUAL") { out.append("virtual") }
        return out.isEmpty ? "input" : out.joined(separator: ", ").prefix(1).uppercased() + out.joined(separator: ", ").dropFirst()
    }
}
