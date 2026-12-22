import SwiftUI
import ReaderCore

struct VoiceList: View {
    @EnvironmentObject var store: ReaderStore
    @EnvironmentObject var player: SpeechPlayer
    @Environment(\.dismiss) var dismiss
    var forBook: UUID? = nil
    @ViewState private var search = ""
    @ViewState private var favoritesOnly = false
    private var selected: String { forBook.flatMap { store.book($0)?.voiceID } ?? store.defaultVoice }
    private var voices: [Voice] { Voice.all.filter { (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) && (!favoritesOnly || store.favoriteVoices.split(separator: ",").contains(Substring($0.id))) } }
    var body: some View {
        List {
            Section {
                Toggle("Favorites only", isOn: $favoritesOnly)
            } footer: { Text("28 Kokoro voices, included and available offline. Tap a voice to select it; tap play to listen to a sample.") }
            ForEach(["American English", "British English"], id: \.self) { group in
                Section(group) {
                    ForEach(voices.filter { $0.group == group }) { voice in
                        HStack(spacing: 12) {
                            Button {
                                if let id = forBook { store.update(id) { $0.voiceID = voice.id }; player.settingsChanged() }
                                else { store.defaultVoice = voice.id }
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        Circle().fill(.quaternary).frame(width: 44, height: 44)
                                        Image(systemName: selected == voice.id ? "checkmark" : "waveform").font(.subheadline.weight(.medium))
                                    }
                                    VStack(alignment: .leading, spacing: 4) { Text(voice.name).font(.body.weight(.medium)); Text(voice.detail).font(.caption).foregroundStyle(.secondary) }
                                    Spacer(minLength: 0)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Button { player.previewing == voice.id ? player.stop() : player.preview(voice) } label: {
                                ZStack {
                                    Image(systemName: player.previewing == voice.id ? "stop.fill" : "play.fill").opacity(player.previewing == voice.id && player.generating ? 0 : 1)
                                    if player.previewing == voice.id && player.generating { ProgressView().allowsHitTesting(false) }
                                }.frame(width: 44, height: 48).contentShape(Rectangle())
                            }.buttonStyle(.borderless).accessibilityLabel("Preview \(voice.name)")
                            Button { store.toggleFavorite(voice.id) } label: {
                                Image(systemName: store.favoriteVoices.split(separator: ",").contains(Substring(voice.id)) ? "heart.fill" : "heart").frame(width: 44, height: 48).contentShape(Rectangle())
                            }.buttonStyle(.borderless).accessibilityLabel("Favorite \(voice.name)")
                        }.padding(.vertical, 4)
                    }
                }
            }
        }
        .alert("Voice preview", isPresented: Binding(get: { forBook != nil && player.error != nil }, set: { if !$0 { player.error = nil } })) {
            Button("OK") { player.error = nil }
        } message: { Text(player.error ?? "") }
        .searchable(text: $search, prompt: "Find a voice")
        .navigationTitle("Voices")
        .toolbar { if forBook != nil { ToolbarItem(placement: .confirmationAction) { Button("Done") { if player.previewing != nil { player.stop() }; dismiss() } } } }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: ReaderStore
    private var listeningTime: String {
        let minutes = Int(store.listeningSeconds / 60)
        return minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
    }
    var body: some View {
        Form {
            ReadingSettingsSections(bookID: nil)
            Section("Activity") {
                NavigationLink { UsageView(log: store.usage) } label: { SettingsRow("Usage", symbol: "chart.bar") }
                LabeledContent("Listening time", value: listeningTime)
                LabeledContent("Books finished", value: "\(store.books.filter(\.finished).count)")
            }
            Section {
                NavigationLink { AudioStorageSettingsView() } label: { SettingsRow("Audio storage", symbol: "internaldrive") }
                NavigationLink { AboutPaperView() } label: { SettingsRow("About Paper", symbol: "info.circle") }
            }
        }.navigationTitle("Settings")
    }
}

struct AudioStorageSettingsView: View {
    @EnvironmentObject var player: SpeechPlayer
    @ViewState private var clear = false
    var body: some View {
        Form {
            Section {
                LabeledContent("Cached audio", value: ByteCountFormatter.string(fromByteCount: player.cacheBytes, countStyle: .file))
                LabeledContent("Limit", value: ByteCountFormatter.string(fromByteCount: 256 * 1_024 * 1_024, countStyle: .memory))
            } footer: { Text("Previously prepared speech is kept for faster replay. Older audio is removed automatically; books and saved places are stored separately.") }
            Section { Button("Clear cached audio", role: .destructive) { clear = true } }
        }.navigationTitle("Audio storage").task { player.refreshCache() }
            .confirmationDialog("Clear cached audio?", isPresented: $clear, titleVisibility: .visible) {
                Button("Clear audio", role: .destructive) { player.clearCache() }
            } message: { Text("Audio can be prepared again when needed. Playback continues, and your books and saved places are kept.") }
    }
}

struct AboutPaperView: View {
    private var version: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "\(version) (\(build))"
    }
    var body: some View {
        Form {
            Section { LabeledContent("Paper", value: version); Text("A personal reading space.").foregroundStyle(.secondary) }
            Section("Privacy") {
                Label("Books and voices stay on your device", systemImage: "iphone")
                Label("No account or subscription", systemImage: "person.crop.circle.badge.checkmark")
                Label("Speech works offline", systemImage: "airplane")
                Text("Online sources connect when you open them. Book text is never sent to a speech service.").font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                NavigationLink("Open-source acknowledgements") {
                    ScrollView { Text(acknowledgements).font(.footnote).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding() }.navigationTitle("Acknowledgements")
                }
            }
        }.navigationTitle("About Paper")
    }
    private var acknowledgements: String {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        return bundle.url(forResource: "Acknowledgements", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "Kokoro · MisakiSwift · BART G2P · Sonic · ZIPFoundation"
    }
}

struct PlaybackSpeedView: View {
    @EnvironmentObject var player: SpeechPlayer
    @Environment(\.dismiss) private var dismiss
    var showsDone = false
    private var speedLabel: String { String(format: "%.1f×", player.speed) }
    var body: some View {
        Form {
            Section {
                HStack {
                    Button { player.setSpeed(player.speed - 0.1) } label: { Image(systemName: "minus").frame(width: 48, height: 48).contentShape(Rectangle()) }
                        .disabled(player.speed <= 0.5).accessibilityLabel("Slower by 0.1")
                    Spacer()
                    Text(speedLabel).font(.system(size: 42, weight: .medium, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    Spacer()
                    Button { player.setSpeed(player.speed + 0.1) } label: { Image(systemName: "plus").frame(width: 48, height: 48).contentShape(Rectangle()) }
                        .disabled(player.speed >= 5).accessibilityLabel("Faster by 0.1")
                }.buttonStyle(.borderless)
                Slider(value: Binding(get: { Double(player.speed) }, set: { player.setSpeed(Float($0)) }), in: 0.5...5, step: 0.1)
                    .accessibilityLabel("Reading speed").accessibilityValue(speedLabel)
            } footer: { HStack { Text("0.5×"); Spacer(); Text("5.0×") }.monospacedDigit() }
            Section("Presets") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach([Float(0.8), 1, 1.5, 2, 2.5, 3], id: \.self) { value in
                        Button { player.setSpeed(value) } label: {
                            Text(String(format: "%.1f×", value)).font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 48)
                                .background(Color.primary.opacity(abs(player.speed - value) < 0.01 ? 0.16 : 0.05), in: RoundedRectangle(cornerRadius: 12)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical, 4)
            }
            Section {
                LabeledContent("Listening pace", value: player.readingEstimate.measured ? "≈\(player.readingEstimate.wordsPerMinute) wpm" : "Measuring…")
                LabeledContent("Remaining", value: player.readingEstimate.remainingLabel)
            } footer: { Text("Speed is saved for this book. Voice pitch stays the same.") }
        }.navigationTitle("Speed")
            .toolbar { if showsDone { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
    }
}

struct SleepTimerSettingsView: View {
    @EnvironmentObject var player: SpeechPlayer
    var body: some View {
        Form {
            if let until = player.sleepUntil {
                Section { HStack { Text("Pausing in"); Spacer(); Text(until, style: .timer).monospacedDigit() } }
            }
            Section("Pause after") {
                ForEach([5, 15, 30, 45, 60], id: \.self) { minutes in
                    Button("\(minutes) minutes") { player.setSleep(minutes: minutes) }.frame(minHeight: 44)
                }
                Button("Turn off") { player.setSleep(minutes: nil) }.disabled(player.sleepUntil == nil)
            }
        }.navigationTitle("Sleep timer")
    }
}
