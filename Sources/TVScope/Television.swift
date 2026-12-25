import SwiftUI
import CryptoKit
import Darwin

struct Nearby:Identifiable,Equatable {
    var id:String {kind+host}
    let kind:String,host:String
    var pairing:Bool {kind.contains("pairing")}
    static func parse(_ raw:String)->[Self] {
        var seen=Set<String>()
        return raw.lines.compactMap{line in
            let w=line.words
            guard w.count>=3,["_adb._tcp","_adb-tls-connect._tcp","_adb-tls-pairing._tcp"].contains(w[1]),
                  let ip=Bridge.endpoint(w[2]),seen.insert(w[1]+ip).inserted else{return nil}
            return Self(kind:w[1],host:ip)
        }
    }
}

extension Bridge {
    /// Prefers the hardware serial; falls back to Android ID on TVs that hide the serial. Output: "<sha256> <source>".
    static let identifier = #"v=$(getprop ro.serialno); src=serial; case "$v" in ""|unknown|UNKNOWN|0123456789ABCDEF) v=$(settings get secure android_id); src=androidid;; esac; case "$v" in ""|null) echo unavailable;; *) echo "$(printf '%s' "$v" | sha256sum | cut -d' ' -f1) $src";; esac"#
    func identify() async throws -> (String, Bool) {
        let w = try await shell(Self.identifier).clean.words
        guard w.count == 2, w[0].match("^[0-9a-f]{64}$") != nil else { throw Failure("Stable TV identity unavailable. Controls are locked.") }
        // Keep serial-based fingerprints identical to 0.2 so remembered TVs and saved originals carry over.
        return (w[1] == "serial" ? w[0] : "aid-" + w[0], w[1] == "serial")
    }
    func fingerprint() async throws -> String { try await identify().0 }
    func verify(_ expected:String) async throws {
        guard try await fingerprint()==expected else {throw Failure("TV identity changed. Select the TV again.")}
    }
    func sample(_ script:String) async throws ->String {
        let s=try await shell(script+"\necho @complete")
        guard s.clean.hasSuffix("@complete") else {throw Failure("Partial response from TV.")}
        return s
    }
}

enum RemoteKey:Int,CaseIterable {
    case up=19,down=20,left=21,right=22,ok=23,home=3,back=4,volumeUp=24,volumeDown=25,mute=164,play=126,pause=127,rewind=89,forward=90,channelUp=166,channelDown=167,source=178,settings=176,sleep=223,wake=224
    var symbol:String {
        switch self {
        case .up:"chevron.up"
        case .down:"chevron.down"
        case .left:"chevron.left"
        case .right:"chevron.right"
        case .ok:"circle.inset.filled"
        case .home:"house"
        case .back:"arrow.uturn.backward"
        case .volumeUp:"speaker.plus"
        case .volumeDown:"speaker.minus"
        case .mute:"speaker.slash"
        case .play:"play.fill"
        case .pause:"pause.fill"
        case .rewind:"backward.fill"
        case .forward:"forward.fill"
        case .channelUp:"plus"
        case .channelDown:"minus"
        case .source:"rectangle.connected.to.line.below"
        case .settings:"gearshape"
        case .sleep:"moon"
        case .wake:"sun.max"
        }
    }
    var title:String {
        switch self {
        case .up:"Up"
        case .down:"Down"
        case .left:"Left"
        case .right:"Right"
        case .ok:"OK"
        case .home:"Home"
        case .back:"Back"
        case .volumeUp:"Volume up"
        case .volumeDown:"Volume down"
        case .mute:"Mute"
        case .play:"Play / Pause"
        case .pause:"Pause"
        case .rewind:"Rewind"
        case .forward:"Fast forward"
        case .channelUp:"Channel up"
        case .channelDown:"Channel down"
        case .source:"Input"
        case .settings:"Settings"
        case .sleep:"Sleep"
        case .wake:"Wake"
        }
    }
}
enum Screen:String,CaseIterable,Identifiable {
    case settings="SETTINGS",picture="DISPLAY_SETTINGS",sound="SOUND_SETTINGS",wifi="WIFI_SETTINGS",apps="MANAGE_APPLICATIONS_SETTINGS",storage="INTERNAL_STORAGE_SETTINGS",accessibility="ACCESSIBILITY_SETTINGS",date="DATE_SETTINGS",about="DEVICE_INFO_SETTINGS",developer="APPLICATION_DEVELOPMENT_SETTINGS",remote="REMOTE_CONTROL_SETTINGS"
    var id:String {rawValue}
    var action:String {self == .remote ? "com.sony.dtv.intent.action."+rawValue:"android.settings."+rawValue}
    var title:String {
        switch self {
        case .settings:"All settings"
        case .picture:"Picture"
        case .sound:"Display & Sound"
        case .wifi:"Network & Internet"
        case .apps:"Apps"
        case .storage:"Storage"
        case .accessibility:"Accessibility"
        case .date:"Date & time"
        case .about:"About"
        case .developer:"Developer options"
        case .remote:"Remotes & accessories"
        }
    }
    var symbol:String {
        switch self {
        case .settings:"gearshape"
        case .picture:"sparkles.tv"
        case .sound:"hifispeaker"
        case .wifi:"wifi"
        case .apps:"square.grid.2x2"
        case .storage:"internaldrive"
        case .accessibility:"accessibility"
        case .date:"clock"
        case .about:"info.circle"
        case .developer:"hammer"
        case .remote:"av.remote"
        }
    }
}
enum Wake {
    static func packet(_ mac:String)->[UInt8]? {
        let parts=mac.components(separatedBy:":")
        let bytes=parts.compactMap{UInt8($0,radix:16)}
        guard parts.count==6,parts.allSatisfy({$0.count==2}),bytes.count==6,bytes[0]&1==0,
              bytes.contains(where:{$0 != 0}),bytes != [2,0,0,0,0,0] else {return nil}
        return [UInt8](repeating:255,count:6)+Array(repeating:bytes,count:16).flatMap{$0}
    }
    static func send(_ mac:String)throws {
        guard let packet=packet(mac) else{throw Failure("No wake address. Connect while the TV is awake.")}
        let fd=socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP)
        guard fd>=0 else{throw Failure("Network unavailable.")}
        defer{close(fd)}
        var flag:Int32=1
        guard setsockopt(fd,SOL_SOCKET,SO_BROADCAST,&flag,socklen_t(MemoryLayout.size(ofValue:flag)))==0 else{throw Failure("Local broadcast unavailable.")}
        var addr=sockaddr_in()
        addr.sin_len=UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family=sa_family_t(AF_INET);addr.sin_port=UInt16(9).bigEndian
        addr.sin_addr.s_addr=INADDR_BROADCAST
        let sent=withUnsafePointer(to:&addr){ptr in ptr.withMemoryRebound(to:sockaddr.self,capacity:1){dest in packet.withUnsafeBytes{sendto(fd,$0.baseAddress,$0.count,0,dest,socklen_t(MemoryLayout<sockaddr_in>.size))}}}
        guard sent==packet.count else{throw Failure("Wake packet could not be sent. Check Local Network permission.")}
    }
}
extension Report {
    var ssid:String {let s=val("ssid");return s=="<unknown ssid>" ? missing:s}
    var power:String {
        switch val("power","mWakefulness="){
        case "Awake":"Awake"
        case "Asleep":"Standby"
        case "Dreaming":"Screen saver"
        case "Dozing":"Dozing"
        default:missing
        }
    }
    var chip:String {["ro.soc.model:","ro.product.board:"].map{val("id",$0)}.first{$0 != missing} ?? missing}
    var cores:[String]{self["cpu"].lines.compactMap{$0.words.first?.match("^cpu[0-9]+$")}}
    var signal:String {
        guard let n=sample.values["Wi-Fi"],n<0,n > -127 else{return "No signal reading"}
        return n >= -50 ? "Excellent":n >= -65 ? "Good":n >= -75 ? "Fair":"Weak"
    }
    var band:String{
        guard let f=val("wifi","Frequency:").match("[0-9]+").flatMap(Int.init) else{return missing}
        if f==2484{return "2.4 GHz · Ch 14"}
        if (2412...2472).contains(f){return "2.4 GHz · Ch \((f-2407)/5)"}
        if (5000..<5925).contains(f){return "5 GHz · Ch \((f-5000)/5)"}
        if (5955...7115).contains(f){return "6 GHz · Ch \((f-5950)/5)"}
        return missing
    }
    func cached(_ row:TaskRow)->Bool{
        guard allowed(row), let state=val("cached","\(row.uid) ").words.first.flatMap(Int.init) else{return false}
        return (16...19).contains(state)
    }
    var hardware:String {"\(chip)  ·  \(cores.count) cores  ·  "+fmt(Double(self["max"]).map{$0/1e6}," GHz")}
    var memoryLabel:String {fmt(sample.values["Available MiB"]," MiB",0)+" available of "+fmt(sample.values["Total MiB"].map{$0/1024}," GiB",2)}
    var candidates:[TaskRow]{processes.filter(cached).sorted{($0.pss ?? 0)>($1.pss ?? 0)}}
    var bluetoothState:String {
        switch val("bt","ConnectionState:"){
        case "STATE_CONNECTED":"Connected"
        case "STATE_DISCONNECTED":"No active Bluetooth link"
        case "STATE_CONNECTING":"Connecting"
        default:"Not reported by TV"
        }
    }
}
enum Explanation {
    static func value(_ key:String,_ raw:String)->String {
        if ["SBC","AAC","aptX","aptX HD","LDAC"].contains(key),let n=Int(raw){
            return n == -1 ? "Disabled in Bluetooth settings":n==0 ? "Default priority":n>0 ? "Enabled · priority \(n)":"Not reported"
        }
        if raw==missing || raw=="null" || raw.hasPrefix("-1Mbps"){return "Not reported by TV"}
        if raw=="true" {return "Yes"}
        if raw=="false" {return "No"}
        if raw.hasPrefix("STATE_"){return String(raw.dropFirst(6)).capitalized}
        if raw.hasSuffix(" kB"),let n=raw.words.first.flatMap(Double.init){return fmt(n/1024," MiB")}
        if key=="Thermal Status" && raw=="0"{return "No thermal warning reported"}
        if key=="mScreenOffTimeoutSetting",let n=Double(raw){return fmt(n/60000," min",0)}
        if key=="mSupportedHdrTypes" {return raw.components(separatedBy:CharacterSet.decimalDigits.inverted).compactMap{["1":"Dolby Vision","2":"HDR10","3":"HLG","4":"HDR10+"][$0]}.joined(separator:", ")}
        if key=="fps" {return fmt(Double(raw)," Hz")}
        return raw
    }
    static func label(_ key:String)->String{
        let names=["mSupportedHdrTypes":"HDR formats","mScreenOffTimeoutSetting":"Screen timeout","mWakefulness":"Power state","mArcEstablished":"Audio return active","mSystemAudioActivated":"External audio active","mCecVersion":"HDMI control version","ConnectionState":"Connection","Bonded":"Paired devices","mActiveDevice":"Active device","HAL Ready":"Thermal sensor service ready","ro.boot.product.hardware.sku":"Model","ro.soc.model":"Processor","ro.build.version.release":"Android version","ro.build.version.security_patch":"Security update","ro.product.cpu.abilist":"App architectures","MemTotal":"Android-usable RAM","MemAvailable":"Available RAM","MemFree":"Unused RAM","SwapFree":"Available swap","RSSI":"Signal strength","fps":"Panel refresh rate","Wi-Fi":"Signal · dBm","Download":"Receiving · Mbps","Upload":"Sending · Mbps","CPU":"CPU usage · %","Memory":"RAM in use · %","Storage free":"Free storage · GiB"]
        return names[key] ?? key.replacingOccurrences(of:"ro.",with:"").replacingOccurrences(of:".",with:" ").replacingOccurrences(of:"_",with:" ")
    }
}
