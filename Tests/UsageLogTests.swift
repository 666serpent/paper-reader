import XCTest
@testable import StillReader

final class UsageLogTests: XCTestCase {
    @MainActor private final class Session {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var file: URL { directory.appendingPathComponent("Usage/usage-v1.json") }
        var date = ISO8601DateFormatter().date(from: "2026-03-07T23:59:50Z")!
        var instant = ContinuousClock.now
        var cpu = 0.0
        var hot = false
        var battery: Int?
        var memory: UInt64 = 20
        var samples = 0

        func advance(_ seconds: Double) {
            date.addTimeInterval(seconds)
            instant = instant.advanced(by: .seconds(seconds))
        }

        func makeLog(zone: TimeZone = TimeZone(secondsFromGMT: 0)!, version: String = "0.7.0") -> UsageLog {
            UsageLog(file: file, timeZone: zone, version: version) {
                self.samples += 1
                return UsageSample(date: self.date, instant: self.instant, cpu: self.cpu, hot: self.hot,
                                   unpluggedPercent: self.battery, footprintMiB: self.memory)
            }
        }
        func cleanUp() { try? FileManager.default.removeItem(at: directory) }
    }

    func testVisibleReaderClassification() {
        XCTAssertEqual(UsageMode.reader(visible: false, covered: false, following: true, rate: .standard), .menus)
        XCTAssertEqual(UsageMode.reader(visible: true, covered: true, following: true, rate: .proMotion), .menus)
        XCTAssertEqual(UsageMode.reader(visible: true, covered: false, following: false, rate: .standard), .book)
        XCTAssertEqual(UsageMode.reader(visible: true, covered: false, following: true, rate: .standard), .focus60)
        XCTAssertEqual(UsageMode.reader(visible: true, covered: false, following: true, rate: .proMotion), .focus120)
        XCTAssertEqual(UsageMode.reader(visible: true, covered: false, following: true, rate: .proMotion, saver: true), .saver)
        XCTAssertEqual(UsageMode.reader(visible: true, covered: false, following: false, rate: .standard, saver: true), .book)
        XCTAssertTrue(UsageMode.saver.focused)
    }

    @MainActor func testLockAndBackgroundAudioNeverCountAsScreenTime() async throws {
        let clock = Session()
        defer { clock.cleanUp() }
        clock.advance(60)
        let log = clock.makeLog()
        log.setForeground(true)
        clock.advance(11)
        log.show(.book)
        clock.advance(13)
        log.show(.focus120)
        clock.advance(17)
        for _ in 0..<100 {
            log.show(.focus120)
            log.setForeground(true)
            log.checkpointIfNeeded()
        }
        XCTAssertEqual(clock.samples, 3)
        let first = log.snapshot(days: 1)
        XCTAssertEqual(first, log.snapshot(days: 1))
        log.setForeground(false)
        clock.advance(600)
        clock.cpu += 300
        log.deviceStateChanged()
        log.show(.focus60)
        log.setForeground(true)
        clock.advance(19)
        log.setForeground(false)
        let day = try XCTUnwrap(log.snapshot(days: 1).values.first)
        XCTAssertEqual(day[.menus].seconds, 11)
        XCTAssertEqual(day[.book].seconds, 13)
        XCTAssertEqual(day[.focus120].seconds, 17)
        XCTAssertEqual(day[.focus60].seconds, 19)
        XCTAssertEqual(day.focus.cpuSeconds, 0)
        XCTAssertEqual(day.totalSeconds, 60)
        XCTAssertFalse(log.saveFailed)
    }

    @MainActor func testFocusDiagnosticsExcludeUnknownAndChargingIntervals() async throws {
        let clock = Session()
        defer { clock.cleanUp() }
        clock.advance(30)
        clock.battery = 81
        let log = clock.makeLog()
        log.show(.focus60)
        log.setForeground(true)
        clock.advance(120)
        clock.cpu = 80
        clock.hot = true
        clock.battery = 79
        clock.memory = 986
        log.deviceStateChanged()
        clock.advance(5)
        clock.battery = nil
        clock.cpu = 81
        clock.memory = 56
        log.deviceStateChanged()
        clock.advance(30)
        clock.battery = 85
        clock.hot = false
        log.deviceStateChanged()
        clock.advance(20)
        clock.battery = 86
        log.setForeground(false)
        let data = try XCTUnwrap(log.snapshot(days: 1).values.first).focus
        XCTAssertEqual(data.seconds, 175)
        XCTAssertEqual(data.cpuSeconds, 81)
        XCTAssertEqual(data.hotSeconds, 35)
        XCTAssertEqual(data.sampledHighMiB, 986)
        XCTAssertEqual(data.unpluggedSeconds, 120)
        XCTAssertEqual(data.batteryPoints, 2)
    }

    @MainActor func testMidnightRelaunchVersionChangeAndClear() async throws {
        let clock = Session()
        defer { clock.cleanUp() }
        let log = clock.makeLog()
        log.setForeground(true)
        clock.advance(40)
        clock.cpu = 8
        log.setForeground(false)
        clock.advance(30)
        let reopened = clock.makeLog(version: "0.7.1")
        reopened.setForeground(true)
        clock.advance(5)
        let days = reopened.snapshot(days: 7)
        XCTAssertEqual(days["2026-03-07"]?[.menus].seconds, 10)
        XCTAssertEqual(days["2026-03-07"]?[.menus].cpuSeconds, 2)
        XCTAssertEqual(days["2026-03-08"]?.totalSeconds, 35)
        XCTAssertEqual(days["2026-03-08"]?.versions, ["0.7.0", "0.7.1"])
        XCTAssertEqual(reopened.snapshot(days: 1).count, 1)
        reopened.clear()
        XCTAssertTrue(clock.makeLog().snapshot(days: 7).isEmpty)
        clock.advance(8)
        reopened.setForeground(false)
        XCTAssertEqual(clock.makeLog().snapshot(days: 7).values.first?.totalSeconds, 8)
    }

    @MainActor func testRetentionAcrossShortDayAndWallClockAdjustment() async throws {
        let clock = Session()
        defer { clock.cleanUp() }
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        clock.date = ISO8601DateFormatter().date(from: "2026-03-08T05:00:00Z")!
        let log = clock.makeLog(zone: zone)
        log.setForeground(true)
        clock.advance(23 * 3600 + 1)
        log.setForeground(false)
        XCTAssertEqual(log.snapshot(days: 7)["2026-03-08"]?.totalSeconds, 23 * 3600)
        XCTAssertEqual(log.snapshot(days: 1).values.first?.totalSeconds, 1)
        for _ in 0..<31 {
            clock.advance(86_390)
            log.setForeground(true)
            clock.advance(10)
            log.setForeground(false)
        }
        XCTAssertEqual(log.snapshot(days: 7).count, 7)
        XCTAssertEqual(log.snapshot(days: 90).count, 30)
        let saved = try JSONDecoder().decode(UsageLog.Days.self, from: Data(contentsOf: clock.file))
        XCTAssertEqual(saved.count, 30)
        log.clear()
        log.setForeground(true)
        clock.date.addTimeInterval(3600)
        clock.advance(5)
        XCTAssertEqual(log.snapshot(days: 1).values.first?.totalSeconds, 5)
    }

    @MainActor func testPlaybackCheckpointAndUnavailableStorage() async throws {
        let clock = Session()
        defer { clock.cleanUp() }
        clock.instant = .now.advanced(by: .seconds(-700))
        let log = clock.makeLog()
        log.show(.focus120)
        log.setForeground(true)
        clock.advance(310)
        log.checkpointIfNeeded()
        XCTAssertEqual(clock.makeLog().snapshot(days: 7).values.reduce(0) { $0 + $1.focus.seconds }, 310)
        let disabled = UsageLog(file: nil, sample: { XCTFail("Disabled log must not collect samples"); return .current() })
        disabled.setForeground(true)
        disabled.show(.book)
        disabled.deviceStateChanged()
        disabled.checkpointIfNeeded()
        let invalid = UsageLog(file: clock.directory)
        invalid.setForeground(true)
        invalid.setForeground(false)
        XCTAssertTrue(invalid.saveFailed)
    }
}
