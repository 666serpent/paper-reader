import SwiftUI
import ReaderCore

struct SoundscapeView: View {
    var body: some View { NavigationStack { SoundscapeSettingsView(showsDone: true) } }
}

struct SoundscapeSettingsView: View {
    @EnvironmentObject var store: ReaderStore
    @EnvironmentObject var player: SpeechPlayer
    @Environment(\.dismiss) private var dismiss
    var showsDone = false
    var body: some View {
            List {
                Section {
                    ForEach(Soundscape.allCases) { scene in
                        Button { store.soundscape = scene; player.updateAmbience() } label: {
                            HStack(spacing: 16) {
                                Image(systemName: scene.symbol).font(.title3).frame(width: 30)
                                Text(scene.title).foregroundStyle(.primary)
                                Spacer()
                                if store.soundscape == scene { Image(systemName: "checkmark") }
                            }.padding(.vertical, 7)
                        }.buttonStyle(.plain)
                    }
                } footer: { Text("Offline soundscapes. No audio files to download. They follow narration and keep their pace when the voice speeds up.") }
                Section("Volume") {
                    Slider(value: Binding(get: { store.soundscapeVolume }, set: { player.setAmbienceVolume($0) }), in: 0...1)
                        .accessibilityLabel("Soundscape volume")
                    if !player.playing {
                        Button(player.ambiencePreviewing ? "Stop preview" : "Preview sound", systemImage: player.ambiencePreviewing ? "stop.fill" : "play.fill") { player.toggleAmbiencePreview() }
                            .disabled(store.soundscape == .off)
                    }
                }
            }.navigationTitle("Soundscapes")
                .toolbar { if showsDone { ToolbarItem(placement: .confirmationAction) { Button("Done") { if player.ambiencePreviewing { player.toggleAmbiencePreview() }; dismiss() } } } }
                .onDisappear { if player.ambiencePreviewing { player.toggleAmbiencePreview() } }
    }
}
