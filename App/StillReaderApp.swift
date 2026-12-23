import SwiftUI
#if os(iOS)
import UIKit
#endif

// Explicitly use the property-wrapper form across SwiftUI SDK versions.
typealias ViewState<Value> = SwiftUI.State<Value>

@main struct StillReaderApp: App {
    @StateObject private var store = ReaderStore()
    @StateObject private var player = SpeechPlayer()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store).environmentObject(player)
                .preferredColorScheme(store.colorScheme)
                .tint(Color.primary)
                .task {
                    player.connect(store)
                    try? await player.worker.prepare()
                    #if DEBUG
                    await PlaybackSmoke.run(store: store, player: player)
                    #endif
                    await player.prepareNeuralEngine()
                }
                .onOpenURL { url in Task { await store.importFile(url) } }
                .onChange(of: scenePhase, initial: true) { previous, phase in
                    store.usage.setForeground(phase == .active)
                    if previous == .active, phase != .active {
                        player.saveReadingPlace(); player.flushListening(); store.flush()
                    }
                    // Inactive also means Control Center or a call banner.
                    if phase != .inactive { player.setBackground(phase == .background) }
                }
                .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
                    .receive(on: RunLoop.main)) { _ in store.usage.deviceStateChanged() }
                #if os(iOS)
                .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)
                    .receive(on: RunLoop.main)) { _ in store.usage.deviceStateChanged() }
                #endif
                #if os(macOS)
                .frame(minWidth: 430, minHeight: 760)
                #endif
        }
    }
}

extension View {
    @ViewBuilder func readerChrome(visible: Bool) -> some View {
        #if os(iOS)
        self.toolbar(visible ? .visible : .hidden, for: .navigationBar)
            .statusBarHidden(true)
            .persistentSystemOverlays(.hidden)
        #else
        self
        #endif
    }

    @ViewBuilder func readingGlass() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28))
        } else {
            self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
        }
    }
}


extension View {
    @ViewBuilder func readerCover<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        self.fullScreenCover(isPresented: isPresented, content: content)
        #else
        self.sheet(isPresented: isPresented, content: content)
        #endif
    }
}
