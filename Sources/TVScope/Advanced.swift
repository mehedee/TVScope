import SwiftUI

/// Display, HDR, HDMI and sound. BRAVIA-only rows and cards appear only on Sony TVs.
struct DisplayView: View {
    @EnvironmentObject var m: Monitor
    var body: some View {
        let r = m.report, sony = r.isSony
        let hdr = r["display"].match(#"(?<=mSupportedHdrTypes=)\[[0-9, ]*\]"#) ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    StatTile(title: "Panel", value: r.val("wm", "Physical size:").replacingOccurrences(of: "3840x2160", with: "4K UHD"), caption: "Native resolution of the screen", symbol: "rectangle.inset.filled", tint: Tint.cpu)
                    StatTile(title: "Menu resolution", value: r.val("wm", "Override size:") == missing ? "Native" : r.val("wm", "Override size:").replacingOccurrences(of: "1920x1080", with: "1080p"), caption: "Android draws menus at this size; video still plays in 4K", symbol: "square.grid.3x3", tint: Tint.memory)
                    StatTile(title: "Refresh", value: Explanation.value("fps", r["display"].match(#"(?<=fps=)[0-9.]+"#) ?? missing), caption: "Current panel refresh rate", symbol: "arrow.triangle.2.circlepath", tint: Tint.network)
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
                        Row(label: "Board", value: r.val("id", "ro.product.board:"))
                    }.card().frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 4) {
                        SectionTitle(title: "Software", symbol: "shippingbox")
                        Row(label: "Android", value: r.android)
                        Row(label: "Security update", value: r.val("id", "ro.build.version.security_patch:"))
                        Row(label: r.isSony ? "Sony build" : "Firmware build", value: r.val("id", "ro.build.version.incremental:"))
                        Row(label: "Kernel", value: r.val("kernel"))
                        Row(label: "App types", value: r.val("id", "ro.product.cpu.abilist:").replacingOccurrences(of: ",", with: ", "))
                        Row(label: "Last start", value: reboot(r.val("id", "ro.boot.bootreason:")))
                        Row(label: "Up for", value: uptime(v["Uptime · h"]))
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
            }.padding(.bottom, 20)
        }
    }
    func reboot(_ reason: String) -> String {
        ["cold": "Power on", "reboot": "Restart", "warm": "Restart", "kernel_panic": "Crash recovery", "watchdog": "Watchdog recovery", "shutdown": "Shutdown"][reason.components(separatedBy: ",").first ?? ""] ?? reason
    }
}

struct EventsView: View {
    @EnvironmentObject var m: Monitor
    @State var filter = "All"
    @State var frozen: [String]?
    static let kinds = ["am_crash": ("Crash", "xmark.octagon.fill", Tint.bad), "am_anr": ("Not responding", "hourglass", Tint.warn), "am_kill": ("Stopped by Android", "scissors", Color.secondary),
                        "am_low_memory": ("Low memory", "memorychip", Tint.warn), "am_proc_start": ("Started", "play.circle", Tint.good), "am_proc_died": ("Closed", "stop.circle", Color.secondary)]
    var body: some View {
        let events = (frozen ?? m.report.events).filter { filter == "All" || $0.contains(filter) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("", selection: $filter) {
                    Text("All").tag("All")
                    ForEach(Self.kinds.keys.sorted(), id: \.self) { Text(Self.kinds[$0]!.0).tag($0) }
                }.pickerStyle(.segmented)
                Button(frozen == nil ? "Freeze" : "Resume") { frozen = frozen == nil ? m.report.events : nil }
            }
            Text("Recent app lifecycle events from Android's event log (last 250 entries). Times use the TV clock. Raw log messages are never stored or exported.").font(.caption).foregroundStyle(.secondary)
            List(Array(events.enumerated()), id: \.offset) { _, line in
                let w = line.words
                let kind = w.first(where: { $0.hasPrefix("am_") }).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ":")) } ?? ""
                let meta = Self.kinds[kind] ?? (kind, "circle", Color.secondary)
                let subject = w.dropFirst(3).joined(separator: " ").clean
                HStack(spacing: 10) {
                    Image(systemName: meta.1).foregroundStyle(meta.2).frame(width: 20)
                    Text(meta.0).fontWeight(.medium).frame(width: 140, alignment: .leading)
                    Text(subject.packagePart.isPackage ? AppInfo.friendlyName(subject.packagePart) : subject).lineLimit(1)
                    Spacer()
                    Text(w.prefix(2).joined(separator: " ")).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
            .listStyle(.inset).scrollContentBackground(.hidden).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay { if events.isEmpty { Empty(title: "No events", symbol: "checkmark.circle") } }
        }
    }
}

/// Every reading in one place, translated where we know the meaning, with the raw value alongside.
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
