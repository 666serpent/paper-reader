import SwiftUI
import ReaderCore

struct ReaderView: View {
    @EnvironmentObject var store: ReaderStore
    @EnvironmentObject var player: SpeechPlayer
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let bookID: UUID
    @ViewState private var contents = false
    @ViewState private var voices = false
    @ViewState private var options = false
    @ViewState private var speedOptions = false
    @ViewState private var imageData: Data?
    @ViewState private var focusedLine: FocusedReadingLine?
    @ViewState private var lastReplaySwipeTime: TimeInterval?
    @ViewState private var controlsHeight: CGFloat = 0
    private struct FocusedReadingLine: Equatable {
        let blockID: UUID
        let line: ReadingTextLine
        var id: String { "spoken-line-\(blockID)-\(line.characters.location)" }
    }
    private var book: Book? { store.book(bookID) }
    private var controlsVisible: Bool { !player.playing }
    private var background: Color { store.pageBackground }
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
                    VStack(spacing: 3) { Text(book?.title ?? "Reader").font(.subheadline.weight(.semibold)).lineLimit(1); Text(book?.author ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1) }.frame(maxWidth: 240)
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Contents & bookmarks", systemImage: "list.bullet") { contents = true }
                        Button("Reader settings", systemImage: "slider.horizontal.3") { options = true }

                    } label: { Image(systemName: "ellipsis").accessibilityLabel("Reader menu") }
                }
            }
            .foregroundStyle(store.pageText)
            .readerChrome(visible: controlsVisible)
        }
        .alert("Playback", isPresented: Binding(get: { (player.error != nil || store.error != nil) && !voices && !contents && !options && !speedOptions }, set: { if !$0 { player.error = nil; store.error = nil } })) {
            Button("OK") { player.error = nil; store.error = nil }
        } message: { Text(player.error ?? store.error ?? "") }
        .task { player.load(bookID); updateAwake() }
        .onChange(of: store.keepAwake) { _, _ in updateAwake() }
        .onDisappear {
            player.flushListening()
            store.flush()
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = false
            #endif
        }
        .sheet(isPresented: $contents) { contentsView }
        .sheet(isPresented: $voices) { NavigationStack { VoiceList(forBook: bookID) } }
        .sheet(isPresented: $options) { NavigationStack { ReadingOptionsView(bookID: bookID) } }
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
                VStack(alignment: .leading, spacing: store.appearance.paragraphSpacing) {
                    // Extra scroll space lets even the first and last spoken
                    // lines reach the middle; opening still starts at the title.
                    Color.clear.frame(height: max(0, height * 0.9)).accessibilityHidden(true)
                    Text("\(player.position.chapter + 1) OF \(book?.chapters.count ?? 1)")
                        .font(.caption.weight(.medium)).tracking(2).foregroundStyle(.secondary).padding(.top, 28).id("chapterTop")
                        .opacity(player.playing ? 0 : 1).accessibilityHidden(player.playing)
                    ForEach(chapter.blocks) { block in
                        if block.kind == .image {
                            if let book, let asset = block.asset, let url = store.asset(book, asset), let data = try? Data(contentsOf: url), let image = platformImage(data) {
                                Button { imageData = data } label: { image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 6)) }
                                    .buttonStyle(.plain).accessibilityLabel("Open illustration")
                                    .allowsHitTesting(!player.playing)
                            }
                        } else {
                            paragraph(block)
                                .overlay(alignment: .topLeading) {
                                    if let focus = focusedLine, focus.blockID == block.id {
                                        VStack(spacing: 0) {
                                            Color.clear.frame(height: max(0, focus.line.rect.midY))
                                            Color.clear.frame(width: 1, height: 1).id(focus.id)
                                            Spacer(minLength: 0)
                                        }.allowsHitTesting(false).accessibilityHidden(true)
                                    }
                                }
                                .background(alignment: .topLeading) {
                                    #if os(iOS)
                                    if let focus = focusedLine, focus.blockID == block.id {
                                        let progress = min(1, max(0, ((player.activeCharacterPosition ?? Double(focus.line.characters.location)) - Double(focus.line.characters.location)) / Double(max(1, focus.line.characters.length))))
                                        ReadingScrollFollower(targetY: focus.line.rect.minY + focus.line.rect.height * progress,
                                                              focusHeight: store.appearance.focusHeight,
                                                              enabled: player.playing, reduceMotion: reduceMotion)
                                            .frame(width: 1, height: 1).allowsHitTesting(false)
                                    }
                                    #endif
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                                .contextMenu {
                                    if player.playing {
                                        Button("Pause & show controls", systemImage: "pause.fill") { player.pause() }
                                    }
                                    Button("Read from here", systemImage: "play") { player.readBlock(block.id) }
                                    Button("Bookmark", systemImage: "bookmark") {
                                        let index = player.segments.firstIndex(where: { $0.blockID == block.id }) ?? 0
                                        let position = ReadingPosition(chapter: player.position.chapter, segment: index)
                                        store.update(bookID) { if !$0.bookmarks.contains(position) { $0.bookmarks.append(position) } }
                                    }
                                }
                                .id(block.id)
                        }
                    }
                    if !player.playing, player.position.chapter + 1 < (book?.chapters.count ?? 0) {
                        Button("Next chapter", systemImage: "arrow.right") { player.seek(chapter: player.position.chapter + 1, segment: 0); proxy.scrollTo("chapterTop", anchor: .top) }.padding(.vertical, 24)
                    }
                }.padding(.horizontal, store.appearance.margins).padding(.bottom, max(250, height * 0.9)).frame(maxWidth: 700).frame(maxWidth: .infinity)
            }
        }
        .background(background)
        .scrollDisabled(player.playing)
        .scrollIndicators(player.playing ? .hidden : .automatic)
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { location in
            // The floating controls own this area. A tap in their margins must
            // never fall through and accidentally start/hide the player.
            guard player.playing || location.y < height - controlsHeight else { return }
            player.toggle()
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
            if active { centerSpokenLine(proxy) }
            else { lastReplaySwipeTime = nil }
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
    @ViewBuilder private func paragraph(_ block: ReadingBlock) -> some View {
        #if os(iOS)
        NarratedParagraph(text: block.text,
                          fontSize: block.kind == .heading ? store.fontSize * 1.4 : store.fontSize,
                          appearance: store.appearance, textColor: store.pageText, heading: block.kind == .heading,
                          highlight: store.highlightWords && player.activeBlockID == block.id ? player.activeWordRange : nil,
                          highlightColor: store.highlightColor.opacity(0.48),
                          focusCharacter: focusCharacter(in: block)) { line in
            guard player.activeBlockID == block.id else { return }
            let focus = FocusedReadingLine(blockID: block.id, line: line)
            if focusedLine != focus { focusedLine = focus }
        }
        #else
        text(block)
            .font(.system(size: block.kind == .heading ? store.fontSize * 1.4 : store.fontSize, weight: block.kind == .heading ? .semibold : .regular, design: store.serif ? .serif : .default))
            .lineSpacing(store.fontSize * 0.3)
        #endif
    }
    private func focusCharacter(in block: ReadingBlock) -> Int? {
        guard player.activeBlockID == block.id else { return nil }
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
        UIApplication.shared.isIdleTimerDisabled = store.keepAwake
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
                Button { contents = true } label: {
                    Label(player.chapter?.title ?? "Contents", systemImage: "list.bullet")
                        .font(.subheadline.weight(.medium)).lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.accessibilityLabel("Contents and bookmarks")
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
                estimateLabel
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
                    Section("Contents") {
                        ForEach(Array(book.chapters.enumerated()), id: \.element.id) { index, chapter in
                            Button { player.seek(chapter: index, segment: 0); contents = false } label: {
                                HStack { Text(chapter.title).foregroundStyle(.primary); Spacer(); if index == player.position.chapter { Image(systemName: "speaker.wave.2.fill") } }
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
            }.navigationTitle("Contents").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { contents = false } } }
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
