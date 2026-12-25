import XCTest
import SwiftUI
@testable import TVScope

final class DesignTests: XCTestCase {
    /// Every status colour must stay readable as small text on its own 10% pill, in both appearances.
    @MainActor func testStatusColoursMeetContrast() throws {
        for (name, base) in [(NSAppearance.Name.aqua, 0.92), (.darkAqua, 0.20)] {
            try XCTUnwrap(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
                for (i, tint) in Tint.all.enumerated() {
                    let c = NSColor(tint).usingColorSpace(.sRGB)!
                    let text = [c.redComponent, c.greenComponent, c.blueComponent].map(Double.init)
                    let pill = text.map { $0 * 0.10 + base * 0.90 }
                    let l = [luminance(text), luminance(pill)].sorted()
                    XCTAssertGreaterThanOrEqual((l[1] + 0.05) / (l[0] + 0.05), 4.5, "colour \(i) in \(name.rawValue)")
                }
            }
        }
    }
    private func luminance(_ c: [Double]) -> Double {
        let l = c.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
    }

    /// A missing reading is "unknown", never a green tick.
    func testMissingReadingsAreNotHealthy() {
        let checks = HealthCheck.all([:], Report(), redisabled: [])
        XCTAssertEqual(checks.count, 5)
        XCTAssertTrue(checks.allSatisfy { $0.state == .unknown })
        XCTAssertEqual(HealthCheck.summary(checks, online: true).state, .unknown)
    }
    /// A log that was read but holds no app events is good news, not a missing reading.
    func testEmptyEventLogMeansNoCrashes() {
        var r = Report(); r.fields["events"] = ""
        XCTAssertEqual(HealthCheck.all([:], r, redisabled: []).last?.title, "No recent crashes")
        r.fields["eventclock"] = "12-25 15:00:00\n12-24 22:07:31.233"
        r.fields["events"] = "12-25 14:00:00.100 am_crash com.example.app java.lang.IllegalStateException"
        r.updateEvents()
        XCTAssertEqual(HealthCheck.all([:], r, redisabled: []).last?.state, .warn)
    }
    func testHealthSummary() {
        let good = ["Memory": 50.0, "CPU": 10, "Wi-Fi": -50, "Storage free": 4]
        XCTAssertEqual(HealthCheck.summary(HealthCheck.all(good, Report(), redisabled: []), online: true).state, .good)
        XCTAssertEqual(HealthCheck.summary(HealthCheck.all(good, Report(), redisabled: []), online: false).title, "Your TV is offline")
        let one = good.merging(["CPU": 95]) { $1 }
        XCTAssertEqual(HealthCheck.summary(HealthCheck.all(one, Report(), redisabled: []), online: true).title, "CPU is busy")
        let two = one.merging(["Storage free": 0.3]) { $1 }
        let summary = HealthCheck.summary(HealthCheck.all(two, Report(), redisabled: []), online: true)
        XCTAssertEqual(summary.state, .bad)
        XCTAssertEqual(summary.title, "2 things need attention")
    }
}
