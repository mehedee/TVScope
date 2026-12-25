import XCTest
import SwiftUI
@testable import TVScope

final class NavigationTests: XCTestCase {
    /// Every page is reachable: in exactly one place, except Devices, which opens from the TV name.
    func testEveryPageHasOnePlace() {
        let placed = Place.allCases.flatMap(\.areas)
        XCTAssertEqual(placed.count, Set(placed).count)
        XCTAssertEqual(Set(placed), Set(Area.allCases).subtracting([.devices]))
        XCTAssertNil(Area.devices.place)
    }
    /// `-startArea` and saved links use these names; they must keep working.
    func testPageNamesStillOpen() {
        for name in ["Dashboard", "Health Timeline", "Remote", "Play on TV", "Launcher", "Power", "TV Settings", "Schedules", "Wi-Fi & Network",
                     "Bluetooth & Remotes", "CPU", "Memory", "Processes", "Storage", "Apps", "Disabled Apps", "App Updates", "Free Up Memory", "Tune-up",
                     "Display & Sound", "Screen Capture", "System Info", "Event Log", "All Readings", "Devices"] {
            XCTAssertNotNil(Area.named(name), name)
        }
        // Merged pages open the page that took over their content.
        for (old, new) in ["Power": Area.remote, "Disabled Apps": .apps, "Free Up Memory": .cleanUp, "Tune-up": .cleanUp, "Processes": .cpu] {
            XCTAssertEqual(Area.named(old), new); XCTAssertTrue(Area.matching(old, sony: true).contains(new))
        }
        XCTAssertNil(Area.named("Nope"))
    }
    func testPlaceReopensLastTab() {
        var nav = Navigation(area: .dashboard)
        nav.open(.apps); XCTAssertEqual(nav.area, .apps)
        nav.area = .cleanUp
        nav.open(.home); XCTAssertEqual(nav.area, .dashboard)
        nav.open(.apps); XCTAssertEqual(nav.area, .cleanUp)
        nav.area = .devices; XCTAssertNil(nav.area?.place)
        nav.open(.apps); XCTAssertEqual(nav.area, .cleanUp)
    }
    func testFinder() {
        XCTAssertEqual(Area.matching("", sony: true), Area.allCases)
        for area in Area.allCases {
            XCTAssertTrue(Area.matching(area.rawValue, sony: false).contains(area))
            XCTAssertTrue(Area.matching(area.tab(sony: true), sony: true).contains(area))
        }
        XCTAssertEqual(Area.matching("timeline", sony: true), [.health])
        XCTAssertTrue(Area.matching("bravia", sony: true).contains(.display))
        XCTAssertTrue(Area.matching("bravia", sony: false).isEmpty)
        XCTAssertEqual(Set(Area.matching("automation", sony: false)), [.schedules, .settings])
        XCTAssertTrue(Area.matching("zzz", sony: true).isEmpty)
    }
    func testMenuIcons() {
        let icons = Area.allCases.map(\.icon)
        XCTAssertEqual(icons.count, Set(icons).count, "no two pages share an icon")
        for icon in icons + Place.allCases.map(\.icon) {
            XCTAssertNotNil(NSImage(systemSymbolName: icon, accessibilityDescription: nil), icon)
            XCTAssertFalse(icon.hasSuffix(".fill"), icon)
        }
    }
    /// Keys the remote takes from the keyboard; anything else stays with the app.
    func testRemoteKeyboardMap() {
        XCTAssertEqual(RemoteKey.from(.return, "\r"), .ok)
        XCTAssertEqual(RemoteKey.from(.escape, ""), .back)
        XCTAssertEqual(RemoteKey.from("h", "h"), .home)
        XCTAssertEqual(RemoteKey.from("=", "="), .volumeUp)
        XCTAssertNil(RemoteKey.from("q", "q")); XCTAssertNil(RemoteKey.from(.tab, "\t"))
    }
    @MainActor func testTilesWrapWhenNarrow() {
        XCTAssertEqual(EqualHeightRow.columns(4, width: 900), 4)
        XCTAssertEqual(EqualHeightRow.columns(4, width: 540), 2)
        XCTAssertEqual(EqualHeightRow.columns(3, width: 900), 3)
        XCTAssertEqual(EqualHeightRow.columns(2, width: 540), 2)
        XCTAssertEqual(EqualHeightRow.columns(3, width: 300), 1)
    }
}
