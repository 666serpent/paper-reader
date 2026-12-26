import SwiftUI
import ReaderCore

struct ReaderView: View {
    @EnvironmentObject var store: ReaderStore
    @EnvironmentObject var player: SpeechPlayer
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    let bookID: UUID
    @ViewState private var contents = false
    @ViewState private var voices = false
    @ViewState private var options = false
    @ViewState private var speedOptions = false
    @ViewState private var imageData: Data?
    @ViewState private var focusedLine: FocusedReadingLine?
    @ViewState private var lastReplaySwipeTime: TimeInterval?
    @ViewState private var controlsHeight: CGFloat = 0
    @ViewState private var readingReturnDirection: ReadingReturnDirection?
    @ViewState private var readerVisible = false
    #if os(iOS)
    @ViewState private var followState = ReadingFollowState()
    #endif
    private struct FocusedReadingLine: Equatable {
        let blockID: UUID
        let line: ReadingTextLine
        var id: String { "spoken-line-\(blockID)-\(line.characters.location)" }
    }
    private var book: Book? { store.book(bookID) }
    private var controlsVisible: Bool { !player.playing }
    private var background: Color { store.pageBackground }
    private var showingPage: Bool { readerVisible && store.selectedBook == bookID }
    private var covered: Bool { contents || voices || options || speedOptions || imageData != nil || player.error != nil || store.error != nil }
    private var usageMode: UsageMode {
        .reader(visible: showingPage, covered: covered, following: screenPolicy.followsPlayback, rate: store.readingRefreshRate, saver: store.ultraSaver)
    }
    private var screenPolicy: ReadingScreenPolicy {
        ReadingScreenPolicy(keepAwake: store.keepAwake, backgroundListening: store.backgroundListening,
                            readerVisible: showingPage && player.bookID == bookID,
                            sceneActive: scenePhase == .active,
                            playing: player.playing, preparing: player.generating,
                            menuPresented: covered)
    }
    var body: some View {
        NavigationStack {
            GeometryReader { viewport in
                ScrollViewReader { proxy in
                    readingSurface(proxy: proxy, height: viewport.size.height, width: viewport.size.width)
                }
            }
            // Overlay keeps text geometry fixed while the glass panel animates.
            .overlay(alignment: .bottom) {
                VStack(spacing: 0) {
                    if controlsVisible {
                        controls
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { controlsHeight = $0 + 8 }
                            .padding(.horizontal, 12).padding(.bottom, 8)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }.animation(reduceMotion ? .easeOut(duration: 0.1) : .easeOut(duration: 0.2), value: controlsVisible)
            }
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { store.flush(); dismiss() } label: { Image(systemName: "chevron.down").accessibilityLabel("Close reader") } }
                ToolbarItem(placement: .principal) {
                    Button { contents = true } label: {
                        VStack(spacing: 3) {
                            HStack(spacing: 5) {
                                Text(book?.title ?? "Reader").font(.subheadline.weight(.semibold)).lineLimit(1)
                                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            }
                            Text(book?.author ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }.frame(maxWidth: 240, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Chapters and bookmarks, \(book?.title ?? "Reader")")
                }
            }
            .foregroundStyle(store.pageText)
            .readerChrome(visible: controlsVisible)
        }
        .alert("Playback", isPresented: Binding(get: { (player.error != nil || store.error != nil) && !voices && !contents && !options && !speedOptions }, set: { if !$0 { player.error = nil; store.error = nil } })) {
            Button("OK") { player.error = nil; store.error = nil }
        } message: { Text(player.error ?? store.error ?? "") }
        .task { player.load(bookID) }
        .onAppear { readerVisible = true; updateAwake() }
        .onChange(of: screenPolicy.staysAwake) { _, _ in updateAwake() }
        .onChange(of: usageMode, initial: true) { _, mode in store.usage.show(mode) }
        .onDisappear {
            readerVisible = false
            store.usage.show(.menus)
            player.saveReadingPlace()
            player.flushListening()
            store.flush()
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = false
            #endif
        }
        .sheet(isPresented: $contents) { contentsView }
        .sheet(isPresented: $voices) { NavigationStack { VoiceList(forBook: bookID) } }
        .sheet(isPresented: $options) { NavigationStack { ReadingOptionsView(bookID: bookID) }.readerSwitches() }
        .sheet(isPresented: $speedOptions) { speedSheet }
        .sheet(isPresented: Binding(get: { imageData != nil }, set: { if !$0 { imageData = nil } })) {
            if let data = imageData, let image = platformImage(data) {
                NavigationStack { ScrollView([.horizontal, .vertical]) { image.resizable().scaledToFit().frame(minWidth: 350, maxWidth: 1200) }.toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { imageData = nil } } } }
            }
        }
    }
    private func readingSurface(proxy: ScrollViewProxy, height: CGFloat, width: CGFloat) -> some View {
        ScrollView {
            if let chapter = player.chapter {
                let activeBlockID = player.activeBlockID
                let followsPlayback = screenPolicy.followsPlayback
                VStack(alignment: .leading, spacing: store.appearance.paragraphSpacing) {
                    // Extra scroll space lets even the first and last spoken
                    // lines reach the middle; opening still starts at the title.
                    Color.clear.frame(height: max(0, height * 0.9)).accessibilityHidden(true)
                    Text("\(player.position.chapter + 1) OF \(book?.chapters.count ?? 1)")
                        .font(.caption.weight(.medium)).tracking(2).foregroundStyle(.secondary).padding(.top, 28).id("chapterTop")
                        .opacity(player.playing ? 0 : 1).accessibilityHidden(player.playing)
                    ForEach(chapter.blocks) { block in
                        if block.kind == .image {
                            if let book, let asset = block.asset, let url = store.asset(book, asset),
                               let image = StoredPicture.image(url, covering: CGSize(width: min(700, width) * displayScale, height: 0)) {
                                Button { imageData = try? Data(contentsOf: url) } label: { image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 6)) }
                                    .buttonStyle(.plain).accessibilityLabel("Open illustration")
                                    .allowsHitTesting(!player.playing)
                            }
                        } else {
                            let active = block.id == activeBlockID
                            settled(block, unless: active) { paragraph(block, active: active, followsPlayback: followsPlayback)
                                .overlay(alignment: .topLeading) {
                                    if controlsVisible, let focus = focusedLine, focus.blockID == block.id, player.activeBlockID == block.id {
                                        VStack(spacing: 0) {
                                            Color.clear.frame(height: max(0, focus.line.rect.midY))
                                            Color.clear.frame(width: 1, height: 1).id(focus.id)
                                                .onGeometryChange(for: ReadingReturnDirection?.self) { geometry in
                                                    ReadingViewport.returnDirection(lineMidY: geometry.frame(in: .named("readerViewport")).midY,
                                                                                    height: height, bottomObstruction: controlsHeight + 8)
                                                } action: { direction in
                                                    guard !player.playing, focusedLine?.blockID == block.id, player.activeBlockID == block.id else { return }
                                                    readingReturnDirection = direction
                                                }
                                            Spacer(minLength: 0)
                                        }.allowsHitTesting(false).accessibilityHidden(true)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }.id(block.id)
                        }
                    }
                    if !player.playing, player.position.chapter + 1 < (book?.chapters.count ?? 0) {
                        Button("Next chapter", systemImage: "arrow.right") { player.seek(chapter: player.position.chapter + 1, segment: 0); proxy.scrollTo("chapterTop", anchor: .top) }.padding(.vertical, 24)
                    }
                }.padding(.horizontal, store.appearance.margins).padding(.bottom, max(250, height * 0.9)).frame(maxWidth: 700).frame(maxWidth: .infinity)
            }
        }
        .coordinateSpace(name: "readerViewport")
        .background(background)
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
            if controlsVisible, controlsHeight > 0, let direction = readingReturnDirection, focusedLine?.blockID == player.activeBlockID {
                Button {
                    guard let focus = focusedLine else { return }
                    let anchor = ReadingViewport.returnAnchor(height: height, bottomObstruction: controlsHeight + 8)
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
                        proxy.scrollTo(focus.id, anchor: UnitPoint(x: 0.5, y: anchor))
                    }
                } label: {
                    Label("Back to reading", systemImage: direction == .up ? "arrow.up" : "arrow.down")
                        .font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 44)
                        .contentShape(Capsule())
                }
                .buttonStyle(ReaderControlButtonStyle()).readingGlass()
                .accessibilityLabel("Back to current reading line")
                .accessibilityHint("Returns to your place without starting narration")
                .padding(.bottom, controlsHeight + 12)
                .transition(.opacity)
            }
            }.animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: readingReturnDirection)
        }
        .scrollDisabled(player.playing)
        .scrollIndicators(player.playing ? .hidden : .automatic)
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { location in
            // The floating controls own this area. A tap in their margins must
            // never fall through and accidentally start/hide the player.
            guard player.playing || location.y < height - controlsHeight else { return }
            if player.playing { player.pause() }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
            guard player.playing, value.startLocation.x < width * 0.5,
                  value.translation.width > 45, abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let previous = lastReplaySwipeTime.map { now - $0 <= 0.8 } ?? false
            lastReplaySwipeTime = previous ? nil : now
            player.replayParagraph(previous: previous)
        })
        .accessibilityAction(named: Text("Replay paragraph")) { player.replayParagraph() }
        .accessibilityAction(named: Text("Previous paragraph")) { player.replayParagraph(previous: true) }
        .accessibilityAction(named: Text("Pause or resume narration")) { player.toggle() }
        .onChange(of: focusedLine) { _, _ in centerSpokenLine(proxy) }
        .onChange(of: player.playing) { _, active in
            readingReturnDirection = nil
            if active { centerSpokenLine(proxy) }
            else { lastReplaySwipeTime = nil }
        }
        .onChange(of: player.position) { _, _ in
            if focusedLine?.blockID != player.activeBlockID { focusedLine = nil; readingReturnDirection = nil }
        }
        .onChange(of: height) { _, _ in centerSpokenLine(proxy) }
        .onChange(of: player.activeBlockID) { _, id in
            if !player.playing, let id {
                DispatchQueue.main.async { proxy.scrollTo(id, anchor: .top) }
            }
        }
        .onAppear {
            DispatchQueue.main.async {
                if let id = player.activeBlockID { proxy.scrollTo(id, anchor: .top) }
                else { proxy.scrollTo("chapterTop", anchor: .top) }
            }
        }
    }
    @ViewBuilder private func settled(_ block: ReadingBlock, unless active: Bool, @ViewBuilder content: @escaping () -> some View) -> some View {
        #if os(iOS)
        SettledParagraph(look: active ? nil : .init(block: block, appearance: store.appearance, color: store.pageText), content: content).equatable()
        #else
        content()
        #endif
    }
    @ViewBuilder private func paragraph(_ block: ReadingBlock, active: Bool, followsPlayback: Bool) -> some View {
        #if os(iOS)
        NarratedParagraph(text: block.text,
                          fontSize: block.kind == .heading ? store.fontSize * 1.4 : store.fontSize,
                          appearance: store.appearance, textColor: store.pageText, heading: block.kind == .heading,
                          highlight: store.highlightWords && active ? player.activeWordRange : nil,
                          highlightColor: store.highlightColor.opacity(store.ultraSaver ? 0.3 : 0.48),
                          focusCharacter: !player.playing && active ? focusCharacter() : nil,
                          onWordTap: { word in
                              if player.playing { player.pause(); return }
                              if let word { player.readWord(in: block.id, at: word.location) }
                          },
                          followVoice: { player.readingVoice(in: block.id) }, followState: followState,
                          following: followsPlayback && active,
                          highlightsFollowingWord: store.highlightWords,
                          refreshRate: store.readingRefreshRate, turnsPages: store.ultraSaver,
                          reduceMotion: reduceMotion) { line in
            guard !player.playing, player.activeBlockID == block.id else { return }
            let focus = FocusedReadingLine(blockID: block.id, line: line)
            if focusedLine != focus { focusedLine = focus }
        }
        #else
        text(block)
            .font(.system(size: block.kind == .heading ? store.fontSize * 1.4 : store.fontSize, weight: block.kind == .heading ? .semibold : .regular, design: store.serif ? .serif : .default))
            .lineSpacing(store.fontSize * 0.3)
        #endif
    }
    private func focusCharacter() -> Int? {
        if let character = player.activeCharacterPosition { return max(0, Int(character)) }
        guard player.segments.indices.contains(player.position.segment) else { return nil }
        return player.segments[player.position.segment].textRange.location
    }
    private func centerSpokenLine(_ proxy: ScrollViewProxy) {
        #if !os(iOS)
        guard player.playing, let focus = focusedLine, focus.blockID == player.activeBlockID else { return }
        DispatchQueue.main.async {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) { proxy.scrollTo(focus.id, anchor: .center) }
        }
        #endif
    }
    private var estimateLabel: some View {
        HStack(spacing: 8) {
            Text(player.readingEstimate.measured ? "≈\(player.readingEstimate.wordsPerMinute) wpm" : "Measuring pace…")
            Text("·")
            Text(player.readingEstimate.remainingLabel)
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
    }
    private func text(_ block: ReadingBlock) -> Text {
        var attributed = AttributedString(block.text)
        if store.highlightWords, player.activeBlockID == block.id,
           let spoken = player.activeWordRange, let source = Range(spoken, in: block.text),
           let start = AttributedString.Index(source.lowerBound, within: attributed),
           let end = AttributedString.Index(source.upperBound, within: attributed) {
            attributed[start..<end].backgroundColor = store.highlightColor.opacity(0.48)
        }
        return Text(attributed)
    }
    private func updateAwake() {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = screenPolicy.staysAwake
        #endif
    }
    private var speedLabel: String { String(format: "%.1f×", player.speed) }
    private var speedSheet: some View {
        NavigationStack { PlaybackSpeedView(showsDone: true) }
            .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Text(player.chapter?.title ?? "Reading")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(Int((book?.progress ?? 0) * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(player.position.segment), total: Double(max(1, player.segments.count))).tint(.primary).allowsHitTesting(false)
            HStack(spacing: 0) {
                Button { speedOptions = true } label: {
                    Text(speedLabel).font(.subheadline.weight(.semibold)).monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
                }.accessibilityLabel("Reading speed, \(speedLabel)")
                Button { player.skip(-1) } label: {
                    Image(systemName: "backward.end.fill").font(.title3).frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
                }.accessibilityLabel("Previous sentence")
                Button { player.toggle() } label: {
                    ZStack {
                        Circle().fill(Color.primary).frame(width: 56, height: 56)
                        if player.generating { ProgressView().tint(background).allowsHitTesting(false) }
                        else { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title2).foregroundStyle(background).offset(x: player.playing ? 0 : 2) }
                    }.frame(width: 64, height: 64).contentShape(Rectangle())
                }.accessibilityLabel(player.playing ? "Pause" : "Play")
                Button { player.skip(1) } label: {
                    Image(systemName: "forward.end.fill").font(.title3).frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
                }.accessibilityLabel("Next sentence")
                Button { options = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.title3).frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
                }.accessibilityLabel("Reader settings")
            }
            VStack(spacing: 4) {
                if player.settingUpSpeech { Text("Setting up voices for this device, just once…").lineLimit(1).minimumScaleFactor(0.8) }
                else { estimateLabel }
                if let until = player.sleepUntil { Text(until, style: .timer).monospacedDigit() }
            }.font(.caption).foregroundStyle(.secondary).allowsHitTesting(false)
        }
        .buttonStyle(ReaderControlButtonStyle())
        .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: 520)
        .readingGlass()
        .background {
            RoundedRectangle(cornerRadius: 28).fill(.clear)
                .contentShape(RoundedRectangle(cornerRadius: 28))
                .onTapGesture { } // Only the background consumes gaps between buttons.
        }
        .allowsHitTesting(controlsVisible)
    }
    private var contentsView: some View {
        NavigationStack {
            List {
                if let book {
                    Section {
                        Button("Bookmark this position", systemImage: "bookmark") {
                            let position = player.position
                            store.update(bookID) { if !$0.bookmarks.contains(position) { $0.bookmarks.append(position) } }
                        }
                    }
                    Section {
                        ForEach(Array(book.chapters.enumerated()), id: \.element.id) { index, chapter in
                            Button { player.seek(chapter: index, segment: 0); contents = false } label: {
                                HStack { Text(chapter.title).foregroundStyle(.primary); Spacer(); if index == player.position.chapter { Image(systemName: "checkmark") } }
                            }
                        }
                    }
                    if !book.bookmarks.isEmpty {
                        Section("Bookmarks") {
                            ForEach(book.bookmarks, id: \.self) { position in
                                if book.chapters.indices.contains(position.chapter) {
                                    Button {
                                        player.seek(chapter: position.chapter, segment: position.segment); contents = false
                                    } label: { Label(book.chapters[position.chapter].title + " · sentence \(position.segment + 1)", systemImage: "bookmark.fill") }
                                    .swipeActions { Button("Delete", role: .destructive) { store.update(bookID) { $0.bookmarks.removeAll { $0 == position } } } }
                                }
                            }
                        }
                    }
                }
            }.navigationTitle("Chapters").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { contents = false } } }
        }
    }
}

struct ReaderControlButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
