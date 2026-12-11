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
                                        Circle().fill(LinearGradient(colors: [.mint.opacity(0.4), .indigo.opacity(0.4), .orange.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 44, height: 44)
                                        Image(systemName: selected == voice.id ? "checkmark" : "waveform").font(.subheadline.weight(.medium))
                                    }
                                    VStack(alignment: .leading, spacing: 4) { Text(voice.name).font(.body.weight(.medium)); Text(voice.detail).font(.caption).foregroundStyle(.secondary) }
                                    Spacer(minLength: 0)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Button { player.previewing == voice.id ? player.stop() : player.preview(voice) } label: {
                                if player.previewing == voice.id && player.generating { ProgressView().frame(width: 32, height: 40) }
                                else { Image(systemName: player.previewing == voice.id ? "stop.fill" : "play.fill").frame(width: 32, height: 40) }
                            }.buttonStyle(.borderless).accessibilityLabel("Preview \(voice.name)")
                            Button { store.toggleFavorite(voice.id) } label: {
                                Image(systemName: store.favoriteVoices.split(separator: ",").contains(Substring(voice.id)) ? "heart.fill" : "heart").frame(width: 30, height: 40)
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
    @EnvironmentObject var player: SpeechPlayer
    @ViewState private var clear = false
    private var listeningTime: String {
        let minutes = Int(store.listeningSeconds / 60)
        return minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
    }
    private var version: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "Version \(version) (\(build))"
    }
    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: "book.pages.fill").font(.largeTitle).foregroundStyle(.tint).frame(width: 60, height: 60).background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 4) { Text("Paper").font(.title.bold()); Text("A personal reading space").font(.subheadline).foregroundStyle(.secondary); Text(version).font(.caption).foregroundStyle(.tertiary) }
                }.padding(.vertical, 8)
            }
            Section("Reading") {
                NavigationLink("Reading options") { ReadingOptionsView() }
                NavigationLink { VoiceList() } label: { HStack { Text("Default voice"); Spacer(); Text(Voice.all.first { $0.id == store.defaultVoice }?.name ?? "Bella").foregroundStyle(.secondary) } }
            }
            Section("Your reading") {
                LabeledContent("Listening time", value: listeningTime)
                LabeledContent("Books finished", value: "\(store.books.filter(\.finished).count)")
                Text("Counts time actually heard, including replays. Preparing audio and paused time are excluded.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Audio storage") {
                LabeledContent("Cached audio", value: ByteCountFormatter.string(fromByteCount: player.cacheBytes, countStyle: .file))
                LabeledContent("Cache limit", value: "500 MB")
                Button("Clear cached audio", role: .destructive) { clear = true }
            }
            Section("Private by design") {
                Label("Books and voices stay on your device", systemImage: "iphone")
                Label("No account or subscription", systemImage: "person.crop.circle.badge.checkmark")
                Label("Speech works in airplane mode", systemImage: "airplane")
                Text("Online sources connect only when you open them. Your reading text is never sent to a speech service.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Acknowledgements") {
                Text("Kokoro-82M by hexgrad · Apache 2.0\nCore ML engine by Jud · Apache 2.0\nMisakiSwift by mlalma · Apache 2.0\nBART G2P by Jud · Apache 2.0\nZIPFoundation by Thomas Zoesch · MIT").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings").task { player.refreshCache() }
        .confirmationDialog("Clear cached audio?", isPresented: $clear, titleVisibility: .visible) { Button("Clear audio", role: .destructive) { player.clearCache() } } message: { Text("Playback will stop. Speech will be generated again when needed. Your books and saved places are kept.") }
    }
}
