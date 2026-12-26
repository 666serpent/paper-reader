import SwiftUI
import UniformTypeIdentifiers
import ReaderCore

/// The same destinations are used from the reader and the Settings tab.
struct ReadingSettingsSections: View {
    @EnvironmentObject var store: ReaderStore
    let bookID: UUID?
    var body: some View {
        Section("Reading") {
            NavigationLink { TypographySettingsView() } label: { SettingsRow("Text & layout", symbol: "textformat.size", detail: "Font, size, spacing") }
            NavigationLink { PageAppearanceSettingsView() } label: { SettingsRow("Appearance", symbol: "circle.lefthalf.filled", detail: "Page theme and spoken word") }
            NavigationLink { FocusSettingsView() } label: { SettingsRow("Focus & gestures", symbol: "viewfinder", detail: "Follow position and reading controls") }
            Toggle(isOn: $store.ultraSaver) {
                SettingsRow("Ultra battery saver", symbol: "leaf", detail: "A still page that turns by itself, dim on black")
            }
        }
        Section("Listening") {
            NavigationLink { VoiceList(forBook: bookID) } label: {
                SettingsRow(bookID == nil ? "Default voice" : "Voice", symbol: "waveform", detail: Voice.all.first { $0.id == (bookID.flatMap { store.book($0)?.voiceID } ?? store.defaultVoice) }?.name ?? "Bella")
            }
            if bookID != nil {
                NavigationLink { PlaybackSpeedView() } label: { SettingsRow("Speed", symbol: "speedometer", detail: "0.5× to 5.0×") }
                NavigationLink { SleepTimerSettingsView() } label: { SettingsRow("Sleep timer", symbol: "moon") }
            }
            NavigationLink { SoundscapeSettingsView() } label: { SettingsRow("Background sound", symbol: "waveform.path", detail: store.soundscape.title) }
            Toggle(isOn: $store.backgroundListening) {
                SettingsRow("Background listening", symbol: "headphones", detail: "Keep playing when the screen locks or you leave Paper")
            }
        }
    }
}

struct SettingsRow: View {
    let title: String
    let symbol: String
    var detail: String? = nil
    init(_ title: String, symbol: String, detail: String? = nil) { self.title = title; self.symbol = symbol; self.detail = detail }
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.body).frame(width: 26).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).foregroundStyle(.primary)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }.frame(minHeight: 44).contentShape(Rectangle())
    }
}

struct ReadingOptionsView: View {
    @Environment(\.dismiss) private var dismiss
    var bookID: UUID? = nil
    var body: some View {
        Form { ReadingSettingsSections(bookID: bookID) }
            .navigationTitle("Reader settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}

struct TypographySettingsView: View {
    @EnvironmentObject var store: ReaderStore
    @ViewState private var fontImport = false
    private var fonts: [String] { ReaderFonts.builtins + store.importedFonts.filter { !ReaderFonts.builtins.contains($0) } }
    var body: some View {
        Form {
            Section("Text") {
                Picker("Font", selection: $store.appearance.fontName) { ForEach(fonts, id: \.self) { Text(ReaderFonts.displayName($0)).tag($0) } }
                Button("Import a font", systemImage: "textformat") { fontImport = true }
                ReaderAdjustment("Text size", value: $store.appearance.fontSize, range: 10...42, step: 0.5, suffix: " pt")
                Picker("Alignment", selection: $store.appearance.alignment) { ForEach(ReadingAlignment.allCases) { Text($0.title).tag($0) } }
            }
            Section("Spacing") {
                ReaderAdjustment("Line height", value: $store.appearance.lineHeight, range: 1...2.2, step: 0.05, suffix: "×")
                ReaderAdjustment("Paragraphs", value: $store.appearance.paragraphSpacing, range: 0...48, step: 1, suffix: " pt")
                ReaderAdjustment("Letters", value: $store.appearance.letterSpacing, range: -0.5...3, step: 0.1, suffix: " pt")
            }
            Section("Page layout") {
                ReaderAdjustment("Side margins", value: $store.appearance.margins, range: 8...64, step: 1, suffix: " pt")
                ReaderAdjustment("First-line indent", value: $store.appearance.paragraphIndent, range: 0...48, step: 1, suffix: " pt")
                Toggle("Hyphenation", isOn: $store.appearance.hyphenation)
            }
            Section { Button("Reset text & layout") { let theme = store.theme; let focus = store.appearance.focusHeight; store.appearance = ReaderAppearance(); store.appearance.themeID = theme; store.appearance.focusHeight = focus } }
        }
        .safeAreaInset(edge: .top, spacing: 0) { ReadingStylePreview().padding(.horizontal, 16).padding(.vertical, 8).background(.bar) }
        .navigationTitle("Text & layout")
        .fileImporter(isPresented: $fontImport, allowedContentTypes: [UTType(filenameExtension: "ttf") ?? .data, UTType(filenameExtension: "otf") ?? .data, UTType(filenameExtension: "ttc") ?? .data]) { result in
            switch result { case .success(let url): store.importFont(url); case .failure(let error): store.error = error.localizedDescription }
        }
        .alert("Font import", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
    }
}

struct ReaderAdjustment: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let suffix: String
    init(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, suffix: String) {
        self.title = title; _value = value; self.range = range; self.step = step; self.suffix = suffix
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(title); Spacer(); Text(String(format: "%g", value) + suffix).monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: $value, in: range, step: step).accessibilityLabel(title)
        }.padding(.vertical, 6)
    }
}

struct PageAppearanceSettingsView: View {
    @EnvironmentObject var store: ReaderStore
    @ViewState private var newTheme = false
    var body: some View {
        Form {
            Section("Page theme") {
                themeRow("System", id: "System", background: .primary.opacity(0.08), foreground: .primary)
                ForEach(ReaderTheme.builtins + store.customThemes) { theme in
                    themeRow(theme.name, id: theme.id, background: Color(readerHex: theme.background), foreground: Color(readerHex: theme.text))
                }
                Button("Create a theme", systemImage: "plus") { newTheme = true }
                if store.customThemes.contains(where: { $0.id == store.theme }) {
                    Button("Delete selected theme", role: .destructive) { store.customThemes.removeAll { $0.id == store.theme }; store.selectTheme("System") }
                }
                if store.ultraSaver { Text("Ultra battery saver shows dim text on black until you turn it off.").font(.footnote).foregroundStyle(.secondary) }
            }
            Section("Spoken word") {
                Toggle("Highlight spoken word", isOn: $store.highlightWords)
                ColorPicker("Highlight color", selection: Binding(get: { store.highlightColor }, set: { store.setHighlightColor($0) }), supportsOpacity: false)
                Text("Listen to a story.").font(.title3).padding(10).background(store.highlightColor.opacity(0.48), in: RoundedRectangle(cornerRadius: 6))
            }
        }.navigationTitle("Appearance").sheet(isPresented: $newTheme) { ThemeEditorView() }
    }
    private func themeRow(_ title: String, id: String, background: Color, foreground: Color) -> some View {
        Button { store.selectTheme(id) } label: {
            HStack(spacing: 14) {
                Text("Aa").font(.system(size: 18, design: .serif)).foregroundStyle(foreground).frame(width: 44, height: 44).background(background, in: RoundedRectangle(cornerRadius: 10))
                Text(title).foregroundStyle(.primary)
                Spacer()
                if store.theme == id { Image(systemName: "checkmark").fontWeight(.semibold) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(store.theme == id ? .isSelected : [])
    }
}

struct FocusSettingsView: View {
    @EnvironmentObject var store: ReaderStore
    var body: some View {
        Form {
            Section("Follow position") {
                GeometryReader { frame in
                    ZStack(alignment: .top) {
                        RoundedRectangle(cornerRadius: 16).fill(.quaternary.opacity(0.4))
                        VStack(spacing: 12) { ForEach(0..<7) { _ in Capsule().fill(.secondary.opacity(0.2)).frame(height: 3) } }.padding(20)
                        Capsule().fill(store.highlightColor).frame(height: 6).padding(.horizontal, 16).offset(y: frame.size.height * store.appearance.focusHeight - 3)
                    }
                }.frame(height: 145).accessibilityHidden(true)
                ReaderAdjustment("Line position", value: Binding(get: { store.appearance.focusHeight * 100 }, set: { store.appearance.focusHeight = $0 / 100 }), range: 20...80, step: 5, suffix: "% from top")
                Text("The spoken line follows this position. Manual scrolling is locked while listening.").font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Picker("Reading refresh rate", selection: $store.readingRefreshRate) {
                    ForEach(ReadingRefreshRate.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).disabled(store.ultraSaver)
                Toggle("Keep screen awake while listening", isOn: store.backgroundListening ? $store.keepAwake : .constant(true))
                    .disabled(!store.backgroundListening)
            } header: { Text("Screen") } footer: {
                Text((store.ultraSaver ? "Ultra battery saver keeps the page still, so line position and refresh rate don’t apply. "
                      : "Choose 60 Hz to save power or 120 Hz for smoother scrolling on ProMotion displays. iOS controls the actual rate. ")
                     + (store.backgroundListening ? "" : "Without background listening the screen stays on while Paper reads to you. ")
                     + "Normal Auto-Lock resumes when you pause, open a menu or reach the end of the sleep timer.")
            }
            Section("Reading gestures") {
                SettingsRow("Tap while listening", symbol: "hand.tap", detail: "Pause")
                SettingsRow("Tap a word while paused", symbol: "text.cursor", detail: "Read from that word")
                SettingsRow("Swipe right on the left half", symbol: "arrow.uturn.backward", detail: "Replay the current paragraph")
                SettingsRow("Two quick swipes", symbol: "backward.end", detail: "Go to the previous paragraph")
            }
            Section { Text("Play resumes your saved place. Pause to scroll freely or tap a word to start there. Swipe gestures work while listening. Bookmarks are available from the book title.").font(.footnote).foregroundStyle(.secondary) }
        }.navigationTitle("Focus & gestures")
    }
}

struct ReadingStylePreview: View {
    @EnvironmentObject var store: ReaderStore
    private let sample = "A quiet page, a little time. The story opens here, in a voice and a typeface that feel your own.\n\nEvery small adjustment makes room for the way you like to read."
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("LIVE PREVIEW").font(.caption2.weight(.medium)).tracking(1); Spacer(); Text(ReaderFonts.displayName(store.appearance.fontName)).font(.caption2).lineLimit(1) }.foregroundStyle(store.pageText.opacity(0.6))
            ScrollView {
                #if os(iOS)
                VStack(alignment: .leading, spacing: store.appearance.paragraphSpacing) {
                    ForEach(sample.components(separatedBy: "\n\n"), id: \.self) { paragraph in
                        NarratedParagraph(text: paragraph, fontSize: store.fontSize, appearance: store.appearance, textColor: store.pageText,
                                          heading: false, highlight: nil, highlightColor: store.highlightColor, focusCharacter: nil, onLine: { _ in })
                    }
                }.padding(.horizontal, store.appearance.margins)
                #else
                Text(sample).font(.system(size: store.fontSize, design: store.serif ? .serif : .default)).foregroundStyle(store.pageText)
                #endif
            }.frame(height: 130).scrollIndicators(.hidden)
        }.padding(14).background(store.pageBackground, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.1)))
    }
}

struct ThemeEditorView: View {
    @EnvironmentObject var store: ReaderStore
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name = "My theme"
    @ViewState private var background = Color(readerHex: "F7F5F0")
    @ViewState private var text = Color(readerHex: "242424")
    @ViewState private var highlight = Color(readerHex: "B8B8B8")
    var body: some View {
        NavigationStack {
            Form {
                themeFields
                Section { themePreview }
            }
            .navigationTitle("New theme")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: saveTheme)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
    private var themeFields: some View {
        Section {
            TextField("Name", text: $name)
            ColorPicker("Page", selection: $background, supportsOpacity: false)
            ColorPicker("Text", selection: $text, supportsOpacity: false)
            ColorPicker("Spoken word", selection: $highlight, supportsOpacity: false)
        }
    }
    private var themePreview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("A page to make your own.")
            Text("Listen.").padding(4)
                .background(highlight.opacity(0.5), in: RoundedRectangle(cornerRadius: 4))
        }
        .font(.system(size: 24, design: .serif))
        .foregroundStyle(text)
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 150)
        .background(background, in: RoundedRectangle(cornerRadius: 16))
    }
    private func saveTheme() {
        let hex = background.readerHex
        let n = UInt64(hex, radix: 16) ?? 0
        let red = Double((n >> 16) & 255)
        let green = Double((n >> 8) & 255)
        let blue = Double(n & 255)
        let luminance = (0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255
        let theme = ReaderTheme(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                background: hex, text: text.readerHex,
                                highlight: highlight.readerHex, dark: luminance < 0.45)
        store.customThemes.append(theme)
        store.selectTheme(theme.id)
        dismiss()
    }
}
