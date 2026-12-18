import SwiftUI

struct Setup: View {
    @EnvironmentObject var m: Monitor
    @EnvironmentObject var fleet: Fleet
    @State var code = ""
    @State var pairTarget = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    Image(systemName: "tv.and.mediabox.fill").font(.system(size: 34)).foregroundStyle(.white)
                        .frame(width: 70, height: 70)
                        .background(LinearGradient(colors: [Tint.cpu, Tint.memory], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(m.online ? "Connected to \(m.tv?.name ?? m.report.brandModel)" : "Connect your TV").font(.largeTitle.bold())
                        Text(m.online ? m.status : "TV-Monitor talks to your Android TV over your home network. Nothing is installed on the TV.").foregroundStyle(.secondary)
                    }
                }
                if !m.online {
                    VStack(alignment: .leading, spacing: 10) {
                        step(1, "Turn on developer mode", "On the TV: Settings → System → About → select Android TV OS build seven times.")
                        step(2, "Allow network debugging", "Settings → System → Developer options → turn on USB debugging (or Wireless debugging).")
                        step(3, "Pick your TV below", "Then select Allow on the prompt that appears on the TV. Tick Always allow so TV-Monitor reconnects by itself.")
                    }.card()
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionTitle(title: "TVs on your network", symbol: "dot.radiowaves.left.and.right")
                        if fleet.scanning { ProgressView().controlSize(.small); Text("Searching…").foregroundStyle(.secondary) }
                        Button("Search again") { Task { await fleet.discover() } }.disabled(fleet.scanning)
                    }
                    let connected = Set(fleet.devices.compactMap { $0.words.first })
                    ForEach(fleet.nearby) { tv in
                        HStack(spacing: 12) {
                            Image(systemName: "tv").frame(width: 34, height: 34).background(Tint.cpu.opacity(0.15), in: RoundedRectangle(cornerRadius: 9)).foregroundStyle(Tint.cpu)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(fleet.known.first { $0.address == tv.host }?.name ?? "Android TV").fontWeight(.medium)
                                Text(tv.host + (tv.pairing ? " · pairing service" : tv.kind == "_adb-tls-connect._tcp" ? " · wireless debugging" : "")).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if connected.contains(tv.host) { Pill(text: "Connected", color: Tint.good) }
                            if tv.pairing { Button("Pair…") { pairTarget = tv.host } }
                            else if let live = fleet.monitors.first(where: { $0.id == tv.host }) { Button(live.id == m.id ? "Monitoring" : "Switch") { fleet.select(live) }.disabled(live.id == m.id) }
                            else { Button("Connect") { Task { await fleet.connect(tv.host) } }.buttonStyle(.borderedProminent).disabled(fleet.busy) }
                        }
                    }
                    if fleet.nearby.isEmpty && !fleet.scanning { Text("No TVs found yet. Check the TV is on the same network and debugging is on, or enter its address below.").foregroundStyle(.secondary) }
                    Divider()
                    HStack {
                        TextField("TV IP address, e.g. 192.168.1.20", text: $fleet.address).textFieldStyle(.roundedBorder).onSubmit { Task { await fleet.connect() } }
                        Button("Connect") { Task { await fleet.connect() } }.disabled(fleet.busy)
                    }
                    Text("Find the address on the TV under Settings → Network & Internet → your network.").font(.caption).foregroundStyle(.secondary)
                }.card().disabled(fleet.busy)
                if !fleet.notice.isEmpty { Label(fleet.notice, systemImage: "info.circle.fill").foregroundStyle(Tint.cpu).card() }
                if !pairTarget.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(title: "Pair with code", symbol: "number")
                        Text("On the TV, open Wireless debugging → Pair device with pairing code, then enter the six digits. Pairing \(pairTarget).").font(.callout).foregroundStyle(.secondary)
                        HStack {
                            SecureField("Six-digit code", text: $code).textFieldStyle(.roundedBorder).frame(width: 160)
                            Button("Pair") { let value = code, target = pairTarget; code = ""; Task { await fleet.connect(target, code: value); pairTarget = "" } }.buttonStyle(.borderedProminent)
                            Button("Cancel") { pairTarget = ""; code = "" }
                        }
                    }.card()
                }
                if !fleet.known.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(title: "Remembered TVs", symbol: "clock.arrow.circlepath")
                        ForEach(fleet.known) { tv in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(tv.name + " · " + tv.model).fontWeight(.medium)
                                    Text("Last seen \(tv.lastSeen.formatted(.relative(presentation: .named))) at \(tv.address)").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let live = fleet.monitors.first(where: { $0.profile == tv.fingerprint }) { Pill(text: live.id == m.id ? "This TV" : "Connected", color: Tint.good) }
                                else { Button("Connect") { Task { await fleet.connect(tv.address) } } }
                                Button("Forget") { fleet.forget(tv) }.buttonStyle(.borderless)
                            }
                        }
                        Text("TVs are recognised by a one-way fingerprint of their serial number (or Android ID when the serial is hidden), so an IP address change never points controls at the wrong TV.").font(.caption).foregroundStyle(.secondary)
                    }.card()
                }
                if m.online {
                    HStack {
                        Button("Disconnect this TV") { fleet.disconnect(m) }
                        Button("Add another TV") { Task { await fleet.discover() } }
                        Spacer()
                        Text(Bridge.bundled ? "Using the ADB built into TV-Monitor" : "Using ADB at \(Bridge.binary ?? "—")").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.frame(maxWidth: 820, alignment: .leading).padding(.bottom, 20)
        }
        .task { if fleet.nearby.isEmpty { await fleet.discover() } }
    }
    func step(_ n: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.headline).foregroundStyle(.white).frame(width: 26, height: 26).background(Tint.cpu, in: Circle())
            VStack(alignment: .leading, spacing: 2) { Text(title).fontWeight(.semibold); Text(detail).font(.callout).foregroundStyle(.secondary) }
        }
    }
}

struct Preferences: View {
    @EnvironmentObject var m: Monitor
    @EnvironmentObject var fleet: Fleet
    @Environment(\.dismiss) var dismiss
    @AppStorage("controlLevel") var level = ControlLevel.standard.rawValue
    @State var name = ""
    var body: some View {
        VStack {
            Form {
                Section("Your TV") {
                    TextField("Name", text: $name).onSubmit(saveName)
                }
                Section("Control level") {
                    Picker("Control level", selection: $level) { ForEach(ControlLevel.allCases) { Text($0.rawValue).tag($0.rawValue) } }.pickerStyle(.segmented)
                    Text((ControlLevel(rawValue: level) ?? .standard).detail).foregroundStyle(.secondary)
                }
                Section("Sampling") {
                    Picker("Refresh every", selection: $fleet.interval) { ForEach([2, 3, 5, 10, 30], id: \.self) { Text("\($0) seconds").tag($0) } }
                    Text("Processes refresh at most every 5 s and detailed readings every 15 s, to keep the load on the TV low. TVs you aren't looking at, or all TVs while the window is closed, are read once a minute.").foregroundStyle(.secondary)
                }
                Section("Alerts") {
                    ForEach(["CPU", "Memory", "Wi-Fi"], id: \.self) { Threshold(key: $0) }
                }
            }.formStyle(.grouped)
            HStack { Spacer(); Button("Done") { saveName(); m.checkAlerts(); dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding().frame(width: 520, height: 560)
        .onAppear { name = m.tv?.name ?? "Living Room TV" }
    }
    func saveName() {
        guard let i = fleet.known.firstIndex(where: { $0.fingerprint == m.profile }), !name.clean.isEmpty else { return }
        fleet.known[i].name = name.clean; fleet.saveKnown(); m.tv = fleet.known[i]
    }
}

struct Threshold: View {
    let key: String
    @State var number = 0.0
    var body: some View {
        Stepper((key == "Wi-Fi" ? "Warn when Wi-Fi signal ≤ " : "Warn when \(key) ≥ ") + fmt(number, key == "Wi-Fi" ? " dBm" : "%", 0), value: $number, in: key == "Wi-Fi" ? -100 ... -20 : 1...100)
            .onAppear { number = UserDefaults.standard.object(forKey: "limit" + key) as? Double ?? (key == "Wi-Fi" ? -75 : 85) }
            .onChange(of: number) { _, v in UserDefaults.standard.set(v, forKey: "limit" + key) }
    }
}
