import Foundation
import ReaderCore
import Darwin
#if os(iOS)
import UIKit
#endif

enum UsageMode: String, CaseIterable {
    case menus, book, focus60, focus120, saver

    var focused: Bool { self == .focus60 || self == .focus120 || self == .saver }

    static func reader(visible: Bool, covered: Bool, following: Bool, rate: ReadingRefreshRate, saver: Bool = false) -> Self {
        guard visible, !covered else { return .menus }
        guard following else { return .book }
        return saver ? .saver : rate == .standard ? .focus60 : .focus120
    }
}

/// Only accumulated counters reach disk. No session timestamps, book IDs,
/// text, URLs, voice names or raw battery readings are persisted.
struct UsageCounters: Codable, Equatable {
    var seconds = 0.0
    var cpuSeconds = 0.0
    var hotSeconds = 0.0
    var unpluggedSeconds = 0.0
    var batteryPoints = 0.0
    var sampledHighMiB: UInt64 = 0

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(seconds: lhs.seconds + rhs.seconds, cpuSeconds: lhs.cpuSeconds + rhs.cpuSeconds,
             hotSeconds: lhs.hotSeconds + rhs.hotSeconds,
             unpluggedSeconds: lhs.unpluggedSeconds + rhs.unpluggedSeconds,
             batteryPoints: lhs.batteryPoints + rhs.batteryPoints,
             sampledHighMiB: max(lhs.sampledHighMiB, rhs.sampledHighMiB))
    }
}

struct UsageDay: Codable, Equatable {
    private var totals: [String: UsageCounters] = [:]
    var versions: [String] = []
    subscript(mode: UsageMode) -> UsageCounters {
        get { totals[mode.rawValue] ?? UsageCounters() }
        set { totals[mode.rawValue] = newValue }
    }
    var focus: UsageCounters { self[.focus60] + self[.focus120] + self[.saver] }
    var totalSeconds: Double { self[.menus].seconds + self[.book].seconds + focus.seconds }

    mutating func add(_ day: UsageDay) {
        for mode in UsageMode.allCases { self[mode] = self[mode] + day[mode] }
        for version in day.versions where !versions.contains(version) { versions.append(version) }
    }
}

struct UsageSample {
    let date: Date
    let instant: ContinuousClock.Instant
    let cpu: Double
    let hot: Bool
    let unpluggedPercent: Int?
    let footprintMiB: UInt64

    static func memoryMiB() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint / 1_048_576 : 0
    }

    @MainActor static func current() -> Self {
        var stats = rusage()
        getrusage(RUSAGE_SELF, &stats)
        func seconds(_ time: timeval) -> Double {
            Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000
        }
        let thermal = ProcessInfo.processInfo.thermalState
        var level: Int?
        #if os(iOS)
        let device = UIDevice.current
        if device.isBatteryMonitoringEnabled, device.batteryState == .unplugged {
            let value = device.batteryLevel
            if (0...1).contains(value) { level = Int((value * 100).rounded()) }
        }
        #endif
        return Self(date: .now, instant: .now, cpu: seconds(stats.ru_utime) + seconds(stats.ru_stime),
                    hot: thermal == .serious || thermal == .critical, unpluggedPercent: level, footprintMiB: memoryMiB())
    }
}

/// Serialized with the reader's state transitions. No new timers or display
/// callbacks. A snapshot includes the open interval without committing it.
@MainActor final class UsageLog {
    typealias Days = [String: UsageDay]
    private let file: URL?
    private let calendar: Calendar
    private let version: String
    private let sample: @MainActor () -> UsageSample
    private var days: Days = [:]
    private var foreground = false
    private var mode: UsageMode = .menus
    private var start: UsageSample?
    private(set) var saveFailed = false
    #if os(iOS)
    private var enabledBatteryMonitoring = false
    #endif

    init(file: URL?, timeZone: TimeZone = .autoupdatingCurrent,
         version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development",
         sample: @escaping @MainActor () -> UsageSample = { UsageSample.current() }) {
        self.file = file
        self.version = version
        self.sample = sample
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
        guard let file else { return }
        // Register interest before observing thermal-state changes.
        _ = ProcessInfo.processInfo.thermalState
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Days.self, from: data) {
            days = saved
        }
    }

    func setForeground(_ active: Bool) {
        guard file != nil, active != foreground else { return }
        foreground = active
        transition(to: active ? mode : nil)
    }

    func show(_ newMode: UsageMode) {
        guard file != nil, newMode != mode else { return }
        if foreground { transition(to: newMode) }
        mode = newMode
    }

    func deviceStateChanged() {
        if foreground { transition(to: mode) }
    }

    // Piggyback on the player's existing listening-time saves.
    func checkpointIfNeeded() {
        guard let start, start.instant.duration(to: .now) >= .seconds(300) else { return }
        transition(to: mode)
    }

    private func transition(to next: UsageMode?) {
        #if os(iOS)
        let device = UIDevice.current
        if next?.focused == true, !device.isBatteryMonitoringEnabled {
            enabledBatteryMonitoring = true
            device.isBatteryMonitoringEnabled = true
        }
        #endif
        let end = sample()
        if let start {
            record(from: start, to: end, in: &days)
            days = recent(days, count: 30, now: end.date)
            save()
        }
        start = next == nil ? nil : end
        #if os(iOS)
        if next?.focused != true, enabledBatteryMonitoring {
            enabledBatteryMonitoring = false
            device.isBatteryMonitoringEnabled = false
        }
        #endif
    }

    private func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    private func recent(_ history: Days, count: Int, now: Date) -> Days {
        let first = calendar.date(byAdding: .day, value: 1 - min(30, max(1, count)), to: now) ?? now
        let lower = dayKey(first), upper = dayKey(now)
        return history.filter { lower <= $0.key && $0.key <= upper }
    }

    private func record(from start: UsageSample, to end: UsageSample, in history: inout Days) {
        // Duration comes from a monotonic clock. Use local calendar boundaries
        // for day labels, including 23- and 25-hour days.
        let delta = start.instant.duration(to: end.instant).components
        let duration = Double(delta.seconds) + Double(delta.attoseconds) / 1e18
        guard duration > 0 else { return }
        let cpu = max(0, end.cpu - start.cpu)
        var loss: Double?
        if mode.focused, let before = start.unpluggedPercent, let after = end.unpluggedPercent, before >= after {
            loss = Double(before - after)
        }
        var cursor = end.date.addingTimeInterval(-duration)
        while cursor < end.date {
            let midnight = calendar.dateInterval(of: .day, for: cursor)?.end ?? end.date
            let stop = min(end.date, midnight)
            let seconds = stop.timeIntervalSince(cursor)
            guard seconds > 0 else { break }
            let fraction = seconds / duration
            let portion = UsageCounters(seconds: seconds, cpuSeconds: cpu * fraction,
                                        hotSeconds: start.hot ? seconds : 0,
                                        unpluggedSeconds: loss == nil ? 0 : seconds,
                                        batteryPoints: (loss ?? 0) * fraction,
                                        sampledHighMiB: max(start.footprintMiB, end.footprintMiB))
            let key = dayKey(cursor)
            var day = history[key] ?? UsageDay()
            day[mode] = day[mode] + portion
            if !day.versions.contains(version) { day.versions.append(version) }
            history[key] = day
            cursor = stop
        }
    }

    func snapshot(days count: Int) -> Days {
        let end = sample()
        var result = days
        if let start { record(from: start, to: end, in: &result) }
        return recent(result, count: count, now: end.date)
    }

    func clear() {
        days.removeAll()
        if foreground { start = sample() }
        save()
    }

    private func save() {
        guard let file else { return }
        do {
            var folder = file.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var attributes = URLResourceValues()
                attributes.isExcludedFromBackup = true
                try folder.setResourceValues(attributes)
            }
            try JSONEncoder().encode(days).write(to: file, options: .atomic)
            saveFailed = false
        } catch { saveFailed = true }
    }
}
