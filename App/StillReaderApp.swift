import SwiftUI
#if os(iOS)
import UIKit
#endif

// Explicitly use the property-wrapper form across SwiftUI SDK versions.
typealias ViewState<Value> = SwiftUI.State<Value>

@main struct StillReaderApp: App {
    @StateObject private var store = ReaderStore()
    // Not observed here. Every new paragraph would update the whole app.
    @ViewState private var player = SpeechPlayer()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store).environmentObject(player)
                .tint(Color.primary)
                #if os(iOS)
                .background(WindowStyle(scheme: store.colorScheme))
                #else
                .preferredColorScheme(store.colorScheme)
                #endif
                .readerSwitches()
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

#if os(iOS)
/// Themes the whole window. With preferredColorScheme an open reader missed a
/// new theme, and stayed dark when the theme followed iOS again.
private struct WindowStyle: UIViewRepresentable {
    let scheme: ColorScheme?
    final class Marker: UIView {
        private weak var themed: UIWindow?
        var style = UIUserInterfaceStyle.unspecified { didSet { themed?.overrideUserInterfaceStyle = style } }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window else { return }
            themed = window; window.overrideUserInterfaceStyle = style
        }
    }
    func makeUIView(context: Context) -> Marker { Marker() }
    func updateUIView(_ marker: Marker, context: Context) {
        let style: UIUserInterfaceStyle = scheme.map { $0 == .dark ? .dark : .light } ?? .unspecified
        if marker.style != style { marker.style = style }
    }
}

/// The app's tint is white on a dark page, just like the knob of a switch.
private struct ReaderToggleStyle: ToggleStyle {
    @Environment(\.colorScheme) private var scheme
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(scheme == .dark ? .gray : .primary)
    }
}
#endif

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
    /// SwiftUI does not hand a style on to sheets and covers. Each one with
    /// switches needs this again.
    func readerSwitches() -> some View {
        #if os(iOS)
        toggleStyle(ReaderToggleStyle())
        #else
        self
        #endif
    }
    @ViewBuilder func readerCover<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        self.fullScreenCover(isPresented: isPresented, content: content)
        #else
        self.sheet(isPresented: isPresented, content: content)
        #endif
    }
}
