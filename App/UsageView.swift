import SwiftUI

struct UsageView: View {
    let log: UsageLog
    @Environment(\.scenePhase) private var phase
    @ViewState private var period = 7
    @ViewState private var days: UsageLog.Days = [:]
    @ViewState private var confirmClear = false
    private var total: UsageDay { days.values.reduce(into: UsageDay()) { $0.add($1) } }

    var body: some View {
        let activity = total
        let focus = activity.focus
        Form {
            Section {
                Picker("Period", selection: $period) {
                    Text("Today").tag(1)
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                }.pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Time in Paper").font(.subheadline).foregroundStyle(.secondary)
                    Text(time(activity.totalSeconds)).font(.largeTitle.bold()).monospacedDigit()
                }.padding(.vertical, 4)
                row("Menus", "square.grid.2x2", activity[.menus].seconds)
                row("In book", "book", activity[.book].seconds)
                row("Focus mode", "waveform", focus.seconds)
            } footer: {
                Text("In book counts the open page while paused or preparing speech. Focus mode counts visible narration. Menus include the library and reader settings. Locking the phone or leaving Paper stops the count.")
            }

            if focus.seconds > 0 {
                Section {
                    DisclosureGroup("Focus details") {
                        LabeledContent("60 Hz selected", value: time(activity[.focus60].seconds))
                        LabeledContent("120 Hz selected", value: time(activity[.focus120].seconds))
                        LabeledContent("Ultra battery saver", value: time(activity[.saver].seconds))
                        LabeledContent("CPU time", value: time(focus.cpuSeconds))
                        if focus.sampledHighMiB > 0 {
                            LabeledContent("Highest RAM sample", value: "\(focus.sampledHighMiB) MiB")
                        }
                        LabeledContent("High thermal state", value: time(focus.hotSeconds))
                        if focus.unpluggedSeconds >= 60 {
                            LabeledContent("Unplugged", value: time(focus.unpluggedSeconds))
                            LabeledContent("Battery drop", value: "≈\(Int(focus.batteryPoints.rounded()))%")
                        }
                        Text("CPU time adds up across cores. Occasional RAM samples can miss peaks. Heat and battery readings cover the whole phone. Charging and unknown battery readings are excluded.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                ShareLink(item: report) { Label("Share usage report", systemImage: "square.and.arrow.up") }
                Button("Clear usage history", role: .destructive) { confirmClear = true }
            } footer: {
                Text("Paper keeps 30 days of daily totals on this device. The report excludes book titles and text. Pull down to refresh.")
                if log.saveFailed { Text("Recent usage couldn’t be saved to this device.").foregroundStyle(.red) }
            }
        }
        .navigationTitle("Usage")
        .onAppear { reload() }
        .onChange(of: phase) { _, value in if value == .active { reload() } }
        .onChange(of: period) { _, _ in reload() }
        .refreshable { reload() }
        .confirmationDialog("Clear all 30 days of usage?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear usage history", role: .destructive) { log.clear(); reload() }
        } message: { Text("Your books, reading positions and lifetime listening time will stay unchanged.") }
    }

    private func reload() { days = log.snapshot(days: period) }

    private func row(_ title: String, _ symbol: String, _ seconds: Double) -> some View {
        LabeledContent {
            Text(time(seconds)).monospacedDigit()
        } label: { Label(title, systemImage: symbol) }
    }

    private func time(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }

    private var report: String {
        var lines = ["Paper usage · \(period == 1 ? "Today" : "Last \(period) days")",
                     "Foreground only. Hz is the selected rate. Heat and unplugged battery change cover the whole device.",
                     "Day,Versions,Mode,Seconds,CPU seconds,High thermal seconds,Highest RAM sample MiB,Unplugged focus seconds,Battery drop points"]
        for date in days.keys.sorted() {
            guard let day = days[date] else { continue }
            for mode in UsageMode.allCases {
                let data = day[mode]
                guard data.seconds >= 0.5 else { continue }
                let drop = data.unpluggedSeconds > 0 ? "\(Int(data.batteryPoints.rounded()))" : ""
                let cpu = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), data.cpuSeconds)
                lines.append("\(date),\(day.versions.joined(separator: "+")),\(mode.rawValue),\(Int(data.seconds.rounded())),\(cpu),\(Int(data.hotSeconds.rounded())),\(data.sampledHighMiB),\(Int(data.unpluggedSeconds.rounded())),\(drop)")
            }
        }
        return lines.joined(separator: "\n")
    }
}
