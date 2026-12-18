import XCTest
import SwiftUI
@testable import TVMonitor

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
            AnyView(RemoteView()), AnyView(PowerView()), AnyView(SettingsView()), AnyView(AppsView(disabledOnly: false)),
            AnyView(AppsView(disabledOnly: true)), AnyView(FreeMemoryView()), AnyView(DisplayView()), AnyView(SystemView()),
            AnyView(EventsView()), AnyView(ReadingsView()), AnyView(Preferences()), AnyView(MenuBarPanel()),
            AnyView(Root()), AnyView(PlayView()), AnyView(LauncherView()), AnyView(SchedulesView()), AnyView(HealthView()),
            AnyView(UpdatesView()), AnyView(TuneUpView()), AnyView(CaptureView()), AnyView(SettingsWindow()),
            AnyView(HealthBody(health: HealthStore(fingerprint: "render", persist: false))),
        ]
        for view in views {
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
        for view in [AnyView(DisplayView()), AnyView(SystemView()), AnyView(PowerView()), AnyView(Root())] {
            let host = NSHostingView(rootView: view.environmentObject(other).environmentObject(fleet).frame(width: 1100, height: 760))
            host.frame = NSRect(x: 0, y: 0, width: 1100, height: 760)
            host.layoutSubtreeIfNeeded()
            XCTAssertNotNil(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        }
    }
}
