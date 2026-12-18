import XCTest
import SwiftUI
@testable import TVMonitor

final class RenderingTests: XCTestCase {
    @MainActor func testNativePanels() throws {
        _ = NSApplication.shared
        let model = Monitor()
        try model.report.ingest(MonitorTests().fixture + "\n" + MonitorTests().inventory)
        model.history = [model.report.sample]
        let views: [AnyView] = [
            AnyView(Dashboard(area: .constant(.dashboard))), AnyView(Setup()), AnyView(Processes()), AnyView(CPUView()),
            AnyView(MemoryView(area: .constant(.memory))), AnyView(StorageView()), AnyView(WiFiView()), AnyView(BluetoothView()),
            AnyView(RemoteView()), AnyView(PowerView()), AnyView(SettingsView()), AnyView(AppsView(disabledOnly: false)),
            AnyView(AppsView(disabledOnly: true)), AnyView(FreeMemoryView()), AnyView(SonyView()), AnyView(SystemView()),
            AnyView(EventsView()), AnyView(ReadingsView()), AnyView(Preferences()), AnyView(MenuBarPanel()),
            AnyView(Root()),
        ]
        for view in views {
            let host = NSHostingView(rootView: view.environmentObject(model).frame(width: 1100, height: 760))
            host.frame = NSRect(x: 0, y: 0, width: 1100, height: 760)
            host.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            XCTAssertGreaterThan(image.pixelsWide, 0)
        }
    }
}
