import XCTest
import SwiftUI
@testable import TVScope

final class RenderingTests: XCTestCase {
    @MainActor func testNativePanels() throws {
        _ = NSApplication.shared
        let fleet = Fleet()
        let model = Monitor(id: "render-test", fleet: fleet)
        try model.report.ingest(MonitorTests().fixture + "\n" + MonitorTests().inventory)
        model.history = [model.report.sample]
        let views: [AnyView] = [
            AnyView(Dashboard(area: .constant(.dashboard))), AnyView(Setup()), AnyView(Processes()), AnyView(CPUView()),
            AnyView(MemoryView(area: .constant(.memory))), AnyView(StorageView()), AnyView(WiFiView()), AnyView(BluetoothView()),
            AnyView(RemoteView()), AnyView(PowerCard()), AnyView(PowerDetails()), AnyView(NowPlayingCard()), AnyView(SettingsView()), AnyView(AppsView()),
            AnyView(CleanUpView()), AnyView(DisplayView()), AnyView(SystemView()),
            AnyView(EventsView()), AnyView(ReadingsView()), AnyView(Preferences()), AnyView(MenuBarPanel()),
            AnyView(Root()), AnyView(PlayView()), AnyView(LauncherView()), AnyView(SchedulesView()), AnyView(HealthView()),
            AnyView(UpdatesView()), AnyView(CaptureView()), AnyView(SettingsWindow()),
            AnyView(HealthBody(health: HealthStore(fingerprint: "render", persist: false))),
            AnyView(RemotePanel(area: .constant(.dashboard)).frame(width: 244)), AnyView(PageFinder(nav: .constant(Navigation(area: .dashboard)))),
        ]
        for (filter, view) in views.map({ ("Installed", $0) }) + [("Disabled", AnyView(AppsView()))] {
            model.appFilter = filter
            let host = NSHostingView(rootView: view.environmentObject(model).environmentObject(fleet).frame(width: 1100, height: 760))
            host.frame = NSRect(x: 0, y: 0, width: 1100, height: 760)
            host.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            XCTAssertGreaterThan(image.pixelsWide, 0)
        }
        // A non-Sony TV renders the brand-neutral display page without BRAVIA rows.
        let other = Monitor(id: "render-hisense", fleet: fleet)
        try other.report.ingest(MonitorTests().fixture + "\n@id\nro.product.manufacturer: hisense\nro.product.model: 55A6H\n")
        other.history = [other.report.sample]
        XCTAssertFalse(other.report.isSony)
        for view in [AnyView(DisplayView()), AnyView(SystemView()), AnyView(PowerDetails()), AnyView(Root())] {
            let host = NSHostingView(rootView: view.environmentObject(other).environmentObject(fleet).frame(width: 1100, height: 760))
            host.frame = NSRect(x: 0, y: 0, width: 1100, height: 760)
            host.layoutSubtreeIfNeeded()
            XCTAssertNotNil(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        }
    }

    /// Smallest window (1060 pt) with the sidebar at its widest useful size and the remote panel open leaves 520 pt for a page and its tabs.
    @MainActor func testPagesFitTheSmallestWindow() throws {
        _ = NSApplication.shared
        let fleet = Fleet(), model = Monitor(id: "fit-test", fleet: fleet)
        try model.report.ingest(MonitorTests().fixture + "\n" + MonitorTests().inventory)
        model.history = [model.report.sample]
        let shell = Shell(nav: .constant(Navigation(area: .dashboard)))
        for area in Area.allCases {
            // The Remote page hides the panel, so it has the panel's width too.
            let width: CGFloat = area == .remote ? 760 : 520
            var views = [AnyView(shell.page(area))]
            if let place = area.place { views.append(AnyView(PlaceTabs(area: .constant(area), place: place))) }
            for view in views {
                let host = NSHostingController(rootView: view.environmentObject(model).environmentObject(fleet))
                let size = host.sizeThatFits(in: CGSize(width: width, height: 560))
                XCTAssertLessThanOrEqual(size.width, width + 1, area.rawValue)
                if area != .devices { XCTAssertLessThanOrEqual(size.height, 561, area.rawValue) }
            }
        }
    }
}
