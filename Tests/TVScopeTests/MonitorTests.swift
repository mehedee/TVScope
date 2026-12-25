import XCTest
@testable import TVScope

final class MonitorTests:XCTestCase {
    let fixture="""
    @cpu
    cpu  10 0 10 80 0 0 0 0 0 0
    @uptime
    100 90
    @ram
    MemTotal: 2985304 kB
    MemAvailable: 709048 kB
    SwapTotal: 102396 kB
    SwapFree: 848 kB
    @net
    wlan0: 100 1 0 0 0 0 0 0 100 1 0 0 0 0 0 0
    @thermal
    HAL Ready: false
    Thermal Status: 0
    @bt
    Bonded: 2
    @front
    com.sony.dtv.tvx
    @media
    package=com.example.player
    active=true
    @home
    com.example.launcher/.Home
    @user
    package:com.example.player uid:10199
    package:com.example.idle uid:10198
    @ps
    7 10198 12344 0 S com.example.idle
    8 10199 12344 0 S com.example.player
    11 10050 9000 0 S com.sony.dtv.helper
    9 0 0 0 D [Audio driver]
    @pss
    50,000K: Foreground
    20,000K: com.example.player (pid 8)
    12,234K: Cached
    12,234K: com.example.idle (pid 7)
    9,000K: com.sony.dtv.helper (pid 11)
    @ime
    com.example.keyboard
    @wifi
    RSSI: -58
    Link speed: 780Mbps
    Frequency: 5785MHz
    @input
    1: mtkinp_ir_events
    Classes: KEYBOARD | DPAD
    IsExternal: false
    387: channelName='abc com.sony.dtv.tvx (server)'
    """
    let inventory = """
    @packages
    package:com.example.idle versionCode:12  installer=com.android.vending
    package:com.apple.atve.sony.appletv versionCode:3  installer=null
    package:com.android.systemui versionCode:1  installer=null
    @all
    package:com.example.idle
    package:com.apple.atve.sony.appletv
    package:com.android.systemui
    package:com.sony.gone
    @system
    package:com.apple.atve.sony.appletv
    package:com.android.systemui
    @disabled
    package:com.apple.atve.sony.appletv
    @launch
    com.example.idle
    @reason
    com.apple.atve.sony.appletv  com.sony.dtv.sonyselect
    @sizes
    Package Names: ["com.example.idle","com.apple.atve.sony.appletv"]
    App Sizes: [1000,2000]
    App Data Sizes: [300,400]
    Cache Sizes: [50,60]
    """
    func testCounters()throws{
        var r=Report();try r.ingest(fixture)
        XCTAssertNil(r.sample.values["CPU"]);XCTAssertNil(r.sample.values["Temperature"])
        XCTAssertEqual(r.sample.values["Bonded"],2)
        try r.ingest(fixture.replacingOccurrences(of:"10 0 10 80 0",with:"30 0 20 140 10").replacingOccurrences(of:"100 90",with:"102 90").replacingOccurrences(of:"wlan0: 100",with:"wlan0: 250100"))
        XCTAssertEqual(r.sample.values["CPU"],30);XCTAssertEqual(r.sample.values["I/O wait"],10)
        XCTAssertEqual(r.sample.values["Download"],1);XCTAssertEqual(r.sample.values["Upload"],0)
        try r.ingest(fixture);XCTAssertNil(r.sample.values["Download"])
        XCTAssertThrowsError(try r.ingest("offline"))
    }
    func testProtection()throws{
        var r=Report();try r.ingest(fixture)
        XCTAssertEqual(r.processes.filter(r.allowed).map(\.id),[7])
        XCTAssertEqual(r.processes[0].pss,12234)
        XCTAssertTrue(r.processes.first{$0.id==9}!.kernel)
        r.fields["front"]="com.example.idle"
        XCTAssertFalse(r.allowed(r.processes[0]))
        XCTAssertFalse("com.fake;id".isPackage)
        XCTAssertNil(Bridge.endpoint("10.0.0.2:5555;id"))
        XCTAssertEqual(Bridge.endpoint("10.0.0.2"),"10.0.0.2:5555")
    }
    func testActions()async throws{
        let suite=UUID().uuidString
        let d=UserDefaults(suiteName:suite)!
        defer{d.removePersistentDomain(forName:suite)}
        let a=Actions(defaults:d,device:"fixture")
        var value="0.5"
        func fake(_ s:String)async throws->String{
            if s.contains("put global"){XCTAssertEqual(a.original(.window),"0.5");value=s.words.last!}
            return value
        }
        _=try await a.perform(.setting(.window,"0.5","1",false),shell:fake)
        XCTAssertEqual(value,"1")
        _=try await a.perform(.setting(.window,"1","0.5",true),shell:fake)
        XCTAssertEqual(value,"0.5");XCTAssertNil(a.original(.window))
        var r=Report();try r.ingest(fixture)
        for state in ["4 (FOREGROUND_SERVICE)","19 (CACHED_EMPTY)"] {
            var sent=false
            do{
                let result=try await a.perform(.stop(r.processes[0],false)){cmd in
                    if cmd.hasPrefix("cmd activity"){return state}
                    if cmd.hasPrefix("am "){sent=true;return ""}
                    return sent ? self.fixture.replacingOccurrences(of:"7 10198",with:"55 10198"):self.fixture
                }
                XCTAssertTrue(result.contains("Restarted"))
            }catch{XCTAssertTrue(state.hasPrefix("4"))}
            XCTAssertEqual(sent,state.hasPrefix("19"))
        }
    }
    func testMemoryPlan() throws {
        var r = Report(); try r.ingest(fixture)
        let plan = Dictionary(uniqueKeysWithValues: r.memoryPlan.map { ($0.package, $0) })
        XCTAssertEqual(plan["com.example.idle"]?.verdict, .recommended)
        XCTAssertEqual(plan["com.example.player"]?.verdict, .protected)   // active media + Foreground class
        XCTAssertEqual(plan["com.sony.dtv.helper"]?.verdict, .review)      // cached, but a Sony component
        XCTAssertEqual(r.processes.first { $0.id == 7 }?.group, "Cached")
        r.fields["front"] = "com.example.idle"; r.updateProcesses()
        XCTAssertEqual(r.memoryPlan.first { $0.package == "com.example.idle" }?.verdict, .protected)
    }
    func testInventory() throws {
        var r = Report(); try r.ingest(fixture + "\n" + inventory)
        let apps = Dictionary(uniqueKeysWithValues: r.apps.map { ($0.package, $0) })
        let tv = try XCTUnwrap(apps["com.apple.atve.sony.appletv"])
        XCTAssertEqual(tv.name, "Apple TV"); XCTAssertTrue(tv.disabled); XCTAssertTrue(tv.system)
        XCTAssertEqual(tv.disabledReason, "Disabled by Sony Select"); XCTAssertEqual(tv.cacheSize, 60)
        XCTAssertFalse(tv.systemLocked)
        r.fields["reason"] = "com.apple.atve.sony.appletv com.sony.dtv.sonyselect enabled=2"
        XCTAssertEqual(r.computeApps().first { $0.package == tv.package }?.systemLocked, true)
        r.fields["reason"] = "com.apple.atve.sony.appletv enabled=0"
        let byDefault = try XCTUnwrap(r.computeApps().first { $0.package == tv.package })
        XCTAssertFalse(byDefault.systemLocked); XCTAssertEqual(byDefault.disabledReason, "Disabled by firmware default")
        let idle = try XCTUnwrap(apps["com.example.idle"])
        XCTAssertEqual(idle.source, "Google Play"); XCTAssertTrue(idle.launchable); XCTAssertTrue(idle.running); XCTAssertEqual(idle.memoryKiB, 12234)
        XCTAssertEqual(apps["com.sony.gone"]?.installedForUser, false)
        XCTAssertEqual(r.inputDevices.map(\.name), ["mtkinp_ir_events"])
        XCTAssertEqual(r.remoteSummary, "Infrared remote ready")
        XCTAssertEqual(r.band, "5 GHz · Ch 157"); XCTAssertEqual(r.signal, "Good")
        XCTAssertEqual(r.sample.values["Link Mbps"], 780)
    }
    func testAppActionsVerifyAndProtect() async throws {
        let suite = UUID().uuidString, d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        let a = Actions(defaults: d, device: "fixture")
        var disabled = true
        var r = Report(); try r.ingest(fixture + "\n" + inventory)
        let tv = try XCTUnwrap(r.apps.first { $0.package == "com.apple.atve.sony.appletv" })
        func shell(_ c: String) async throws -> String {
            if c.hasPrefix("pm enable") { disabled = false }
            if c.hasPrefix("pm disable-user") { disabled = true }
            if c.hasPrefix("pm list packages -d") { return disabled ? "package:com.apple.atve.sony.appletv" : "" }
            return ""
        }
        _ = try await a.perform(.app(.enable, tv), shell: shell)
        XCTAssertFalse(disabled); XCTAssertEqual(a.appNote(tv.package), "enabled-by-user")
        _ = try await a.perform(.app(.redisable, tv), shell: shell)
        XCTAssertTrue(disabled); XCTAssertNil(a.appNote(tv.package))
        // Firmware refusing the change is reported, not claimed as success.
        do { _ = try await a.perform(.app(.enable, tv)) { c in c.hasPrefix("pm list") ? "package:com.apple.atve.sony.appletv" : "" }; XCTFail() } catch {}
        // Core packages are never touched.
        let ui = try XCTUnwrap(r.apps.first { $0.package == "com.android.systemui" })
        var sent = false
        do { _ = try await a.perform(.app(.disable, ui)) { _ in sent = true; return "" }; XCTFail() } catch {}
        XCTAssertFalse(sent)
    }
    func testParsersAndCommands() {
        XCTAssertEqual(Nearby.parse("adb-test _adb._tcp 10.0.0.5:5555\nx _other._tcp 1.2.3.4:1").map(\.host), ["10.0.0.5:5555"])
        XCTAssertNotNil(Wake.packet("aa:bb:cc:dd:ee:f0")); XCTAssertNil(Wake.packet("01:00:00:00:00:00")); XCTAssertNil(Wake.packet("zz"))
        XCTAssertEqual(Explanation.value("AAC", "-1"), "Disabled in Bluetooth settings")
        XCTAssertEqual(Explanation.value("SBC", "1001"), "Enabled · priority 1001")
        XCTAssertEqual(Option.font.label("1.0"), "Default"); XCTAssertEqual(Option.screenOff.label("600000"), "10 min")
        XCTAssertTrue(Option.reads.contains("settings get secure sleep_timeout"))
        XCTAssertEqual(Change.setting(.font, "1.0", "1.15", false).command, "settings put system font_scale 1.15")
        XCTAssertEqual(AppInfo.friendlyName("com.example.cool_player"), "Example Cool Player")
        XCTAssertTrue(Bridge.detail.contains("settings get global hdmi_control_enabled"))
    }
    func testLiveReadOnly() async throws{
        guard ProcessInfo.processInfo.environment["TV_LIVE"]=="1" else {throw XCTSkip("Opt-in authorized Sony TV required")}
        let devices=try await Bridge.run(["devices","-l"]).lines.filter{$0.contains("BRAVIA") && $0.contains("transport_id:")}
        XCTAssertEqual(devices.count,1)
        let bridge=Bridge(target:try XCTUnwrap(devices.first?.match(#"(?<=transport_id:)\d+"#)))
        var r=Report()
        try await r.ingest(bridge.shell([Bridge.fast,Bridge.tasks,Bridge.detail,Bridge.identity,Bridge.inventory].joined(separator:"\n")))
        let fp=try await bridge.fingerprint(); XCTAssertEqual(fp.count,64)
        XCTAssertEqual(r.model,"KD-50X80K")
        try await Task.sleep(for:.seconds(3))
        try await r.ingest(bridge.shell(Bridge.fast))
        let values=r.sample.values
        let plan=r.memoryPlan
        print("LIVE-HW",r.processor,r.cpuCore,r.cores.count,r.gpu,fmt(r.maxClock),"apps",r.apps.count,"disabled",r.apps.filter(\.disabled).map(\.name),"sized",r.apps.filter{$0.cacheSize != nil}.count)
        print("LIVE-MEM",Dictionary(grouping:plan,by:\.verdict).mapValues{$0.count},"groups",Set(r.processes.compactMap(\.group)).sorted())
        print("LIVE-INPUT",r.inputDevices.map(\.friendly),r.remoteSummary,"wifi",r.signal,r.band,r.wifiStandard)
        XCTAssertEqual(r.processor,"MediaTek MT5835"); XCTAssertEqual(r.cpuCore,"Cortex-A73")
        XCTAssertTrue(r.apps.contains{$0.package=="com.apple.atve.sony.appletv" && $0.disabled && $0.disabledReason=="Disabled by Sony Select"})
        XCTAssertTrue(plan.contains{$0.verdict == .protected}); XCTAssertGreaterThan(r.apps.filter{$0.cacheSize != nil}.count,50)
        print("LIVE",r.model,values,"processes",r.processes.count,"pss",r.processes.filter{$0.pss != nil}.count,"users",r.users.count,"events",r.events.count,"blocked",r.blocked.count,"sections",r.metricGroups.mapValues{$0.count})
        for key in ["CPU","cpu3","Memory","Download","Upload","Bonded","Wi-Fi","Storage free"] {XCTAssertNotNil(values[key],key)}
        XCTAssertNil(values["Temperature"])
        XCTAssertGreaterThan(r.processes.count,100);XCTAssertFalse(r.users.isEmpty)
        XCTAssertTrue(r.processes.contains{$0.pss != nil})
        XCTAssertTrue(r.foreground.isPackage)
        XCTAssertTrue(r["wm"].contains("3840x2160"))
        XCTAssertTrue(r["display"].contains("fps="))
        XCTAssertTrue(r["hdmi"].contains("port_id:"))
    }
    @MainActor func testLiveSession() async throws {
        guard ProcessInfo.processInfo.environment["TV_LIVE"]=="1" else {throw XCTSkip("Requires Sony")}
        let fleet=Fleet.shared
        await fleet.list(auto:true)
        let m=fleet.current
        defer {m.end()}
        for _ in 0..<45 {
            if m.history.count>=3 {break}
            try await Task.sleep(for:.milliseconds(500))
        }
        XCTAssertTrue(m.online,m.status)
        XCTAssertGreaterThanOrEqual(m.history.count,3)
        XCTAssertEqual(m.history.count,m.session.count)
        XCTAssertEqual(m.report.model,"KD-50X80K")
        XCTAssertNotNil(m.values["CPU"])
        XCTAssertEqual(m.session.last?.components(separatedBy:",").count,Monitor.columns.count+1)
        m.paused=true
        let count=m.history.count
        try await Task.sleep(for:.seconds(4))
        XCTAssertEqual(m.history.count,count)
        m.end()
        XCTAssertTrue(m.session.isEmpty)
    }
}