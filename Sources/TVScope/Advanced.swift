import SwiftUI

/// Display, HDR, HDMI and sound. BRAVIA-only rows and cards appear only on Sony TVs.
struct DisplayView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let r = m.report, sony = r.isSony
        let hdr = r["display"].match(#"(?<=mSupportedHdrTypes=)\[[0-9, ]*\]"#) ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EqualHeightRow {
                    StatTile(title: "Panel", value: r.val("wm", "Physical size:").replacingOccurrences(of: "3840x2160", with: "4K UHD"), caption: "Native resolution of the screen", symbol: "rectangle.inset.filled")
                    StatTile(title: "Menu resolution", value: r.val("wm", "Override size:") == missing ? "Native" : r.val("wm", "Override size:").replacingOccurrences(of: "1920x1080", with: "1080p"), caption: "Android draws menus at this size; video still plays in 4K", symbol: "square.grid.3x3")
                    StatTile(title: "Refresh", value: Explanation.value("fps", r["display"].match(#"(?<=fps=)[0-9.]+"#) ?? missing), caption: "Current panel refresh rate", symbol: "arrow.triangle.2.circlepath")
                }
                VStack(alignment: .leading, spacing: 4) {
                    SectionTitle(title: "Picture & HDR")
                    Row(label: "HDR formats", value: Explanation.value("mSupportedHdrTypes", hdr).isEmpty ? missing : Explanation.value("mSupportedHdrTypes", hdr))
                    Row(label: "Display state", value: r["display"].match(#"(?<=state )[A-Z]+"#).map { $0 == "ON" ? "On" : $0.capitalized } ?? missing)
                    Row(label: "Screen density", value: r.val("wm", "Physical density:") + " dpi")
                    if r.model == "KD-50X80K" {
                        Text("This model supports 4K up to 60 Hz with HDR10, HLG and Dolby Vision. HDMI 3 has eARC; HDMI 3 and 4 support Auto Low Latency Mode. It has no VRR or 4K 120 Hz.").font(.callout).foregroundStyle(.secondary).padding(.top, 4)
                        Link("Sony specifications ↗", destination: URL(string: "https://www.sony-asia.com/electronics/support/televisions-projectors-lcd-tvs-android-/kd-50x80k/specifications")!)
                    }
                    Button("Open Picture settings on TV") { m.open(.picture) }.disabled(!m.online).padding(.top, 4)
                }.card()
                VStack(alignment: .leading, spacing: 4) {
                    SectionTitle(title: "HDMI & sound")
                    Row(label: sony ? "BRAVIA Sync" : "HDMI device control (CEC)", value: r.val("options", "hdmi_control_enabled:") == "1" ? "On" : "Off")
                    Row(label: "Soundbar audio return (ARC)", value: r.val("hdmi", "mArcEstablished:") == "true" ? "Active" : "Not in use")
                    Row(label: "Soundbar controls volume", value: r.val("hdmi", "mSystemAudioActivated:") == "true" ? "Yes" : "No")
                    Row(label: "HDMI-CEC version", value: cec(r.val("hdmi", "mCecVersion:")))
                    Row(label: "TV speakers muted", value: Explanation.value("Muted", r.val("audio", "Muted:")))
                    Row(label: "Audio output", value: r.val("audio", "Devices:").lowercased().replacingOccurrences(of: "_", with: " "))
                    TechnicalDetails(pairs: (r["hdmi"] + "\n" + r["audio"]).lines.map { l in let p = l.split(separator: ":", maxSplits: 1); return (String(p.first ?? ""), p.count > 1 ? String(p[1]).clean : "") })
                }.card()
                if sony && !r["gfx"].clean.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    SectionTitle(title: "Sony TV app rendering", subtitle: "Live TV interface only")
                    ForEach(r["gfx"].lines, id: \.self) { l in
                        let p = l.split(separator: ":", maxSplits: 1)
                        Row(label: String(p.first ?? "").replacingOccurrences(of: "Janky frames", with: "Stuttered frames"), value: p.count > 1 ? String(p[1]).clean : "")
                    }
                    Text("These describe the Sony menu interface, not video playback smoothness.").font(.caption).foregroundStyle(.secondary)
                }.card()
                }
            }.padding(.bottom, 20)
        }
    }
    func cec(_ v: String) -> String { ["5": "HDMI-CEC 1.4", "6": "HDMI-CEC 2.0"][v] ?? v }
}

struct SystemView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let r = m.report, v = m.values
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionTitle(title: "Hardware", symbol: "cpu")
                        Row(label: "Model", value: r.brandModel)
                        if !r.maker.isEmpty && r.maker != missing { Row(label: "Maker", value: r.maker.capitalized) }
                        Row(label: "Processor", value: r.processor)
                        Row(label: "CPU", value: "\(r.cores.count) × ARM \(r.cpuCore) · \(fmt(r.maxClock, " GHz", 1))")
                        Row(label: "Graphics", value: r.gpu)
                        Row(label: "Usable RAM", value: fmt(v["Total MiB"].map { $0 / 1024 }, " GB", 2))
                        Row(label: "Storage for apps", value: fmt(v["Storage total"], " GB", 1))
                        TechnicalDetails(pairs: [("Board", r.val("id", "ro.product.board:"))])
                    }.card().frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 4) {
                        SectionTitle(title: "Software", symbol: "shippingbox")
                        Row(label: "Android", value: r.android)
                        Row(label: "Security update", value: r.val("id", "ro.build.version.security_patch:"))
                        Row(label: r.isSony ? "Sony build" : "Firmware build", value: r.val("id", "ro.build.version.incremental:"))
                        Row(label: "Last start", value: reboot(r.val("id", "ro.boot.bootreason:")))
                        Row(label: "Up for", value: uptime(v["Uptime · h"]))
                        TechnicalDetails(pairs: [("Kernel", r.val("kernel")), ("App types", r.val("id", "ro.product.cpu.abilist:").replacingOccurrences(of: ",", with: ", "))])
                    }.card().frame(maxWidth: .infinity)
                }
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionTitle(title: "Sensors & power", symbol: "thermometer.medium")
                        Row(label: "Temperature", value: v["Temperature"].map { fmt($0, " °C") } ?? "Not available on this TV", note: v["Temperature"] == nil ? "This TV doesn't publish temperature sensors to ADB. Sustained high CPU (\(fmt(v["CPU"], "%", 0)) now) and thermal warnings are the indirect heat signs." : nil)
                        Row(label: "Thermal warnings", value: Explanation.value("Thermal Status", r.val("thermal", "Thermal Status:")))
                        Row(label: "USB connections since boot", value: r.val("usb", "num_connects").replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "=", with: "").clean)
                    }.card().frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 4) {
                        SectionTitle(title: "Software inventory", symbol: "square.stack.3d.up")
                        Row(label: "Packages", value: String(r["packages"].lines.count))
                        Row(label: "Apps you installed", value: String(r.apps.filter { !$0.system }.count))
                        Row(label: "Disabled", value: String(r["disabled"].lines.count))
                        Row(label: "Android services", value: String(r["services"].lines.dropFirst().count))
                        DisclosureGroup("Hardware features") { Text(r["features"].lines.map { $0.replacingOccurrences(of: "feature:", with: "") }.joined(separator: "\n")).font(.caption.monospaced()).textSelection(.enabled) }
                    }.card().frame(maxWidth: .infinity)
                }
                PowerDetails()
            }.padding(.bottom, 20)
        }
    }
    func reboot(_ reason: String) -> String {
        ["cold": "Power on", "reboot": "Restart", "warm": "Restart", "kernel_panic": "Crash recovery", "watchdog": "Watchdog recovery", "shutdown": "Shutdown"][reason.components(separatedBy: ",").first ?? ""] ?? reason
    }
}

struct EventsView: View {
    @EnvironmentObject var m: Monitor
    @State var filter: LogEvent.Kind?
    @State var frozen: [LogEvent]?
    static func look(_ kind: LogEvent.Kind) -> (String, String, Color) {
        switch kind {
        case .crash: ("Crash", "xmark.octagon.fill", Tint.bad)
        case .freeze: ("Not responding", "hourglass", Tint.warn)
        case .lowMemory: ("Low memory", "memorychip", Tint.warn)
        case .stopped: ("Stopped by Android", "scissors", .secondary)
        case .closed: ("Closed", "stop.circle", .secondary)
        case .started: ("Started", "play.circle", Tint.good)
        }
    }
    var body: some View {
        let events = (frozen ?? m.report.events).filter { filter == nil || $0.kind == filter }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Show", selection: $filter) {
                    Text("All").tag(LogEvent.Kind?.none)
                    ForEach(LogEvent.Kind.allCases, id: \.self) { Text(Self.look($0).0).tag(Optional($0)) }
                }.fixedSize()
                Spacer()
                Button(frozen == nil ? "Freeze" : "Resume") { frozen = frozen == nil ? m.report.events : nil }
            }
            Text("Newest first. The TV's log goes back to \(m.report.eventsSince.map(when) ?? "an unknown time"); the last 200 app starts and stops and 50 crashes are shown. Raw log messages are never stored or exported.").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                        let look = Self.look(e.kind)
                        HStack(spacing: 10) {
                            Image(systemName: look.1).foregroundStyle(look.2).frame(width: 20)
                            Text(look.0).fontWeight(.medium).lineLimit(1).frame(width: 130, alignment: .leading)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(e.name).lineLimit(1)
                                if !e.reason.isEmpty { Text(e.reason).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            }
                            Spacer()
                            Text(when(e.date)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }.padding(.horizontal, 12).padding(.vertical, 6)
                        Divider().padding(.leading, 42)
                    }
                }
            }
            .surface()
            .overlay { if events.isEmpty { Empty(title: "No events", symbol: "checkmark.circle") } }
        }
    }
}

struct ReadingsView: View {
    @EnvironmentObject var m: Monitor
    @State var query = ""
    var body: some View {
        let groups = m.report.metricGroups
        VStack(alignment: .leading, spacing: 12) {
            TextField("Filter readings", text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(groups.keys.sorted(), id: \.self) { group in
                        let dict = groups[group] ?? [:]
                        let keys = dict.keys.sorted().filter { k in query.isEmpty || (group + k + (dict[k] ?? "") + Explanation.label(k)).localizedCaseInsensitiveContains(query) }
                        if !keys.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                SectionTitle(title: group)
                                ForEach(keys, id: \.self) { k in
                                    let raw = dict[k] ?? missing
                                    let friendly = Explanation.value(k, raw)
                                    Row(label: Explanation.label(k), value: friendly, note: friendly == raw ? nil : "Raw: \(k) = \(raw)")
                                    Divider().opacity(0.4)
                                }
                            }.card()
                        }
                    }
                }.padding(.bottom, 20)
            }
        }
    }
}
