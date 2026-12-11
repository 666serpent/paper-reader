import SwiftUI
import UniformTypeIdentifiers
import ReaderCore

struct ReadingOptionsView: View {
    @EnvironmentObject var store: ReaderStore
    @Environment(\.dismiss) private var dismiss
    @ViewState private var fontImport = false
    @ViewState private var newTheme = false
    @ViewState private var ambience = false
    private var fonts: [String] { ReaderFonts.builtins + store.importedFonts.filter { !ReaderFonts.builtins.contains($0) } }
    var body: some View {
        Form {
            Section("Typeface") {
                Picker("Font", selection: $store.appearance.fontName) { ForEach(fonts, id: \.self) { Text($0).tag($0) } }
                Button("Import a font", systemImage: "textformat") { fontImport = true }
                adjustment("Text size", value: $store.appearance.fontSize, range: 10...42, step: 0.5, suffix: " pt")
            }
            Section("Page layout") {
                Picker("Alignment", selection: $store.appearance.alignment) {
                    ForEach(ReadingAlignment.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                adjustment("Line height", value: $store.appearance.lineHeight, range: 1...2.2, step: 0.05, suffix: "×")
                adjustment("Paragraph spacing", value: $store.appearance.paragraphSpacing, range: 0...48, step: 1, suffix: " pt")
                adjustment("Letter spacing", value: $store.appearance.letterSpacing, range: -0.5...3, step: 0.1, suffix: " pt")
                adjustment("Side margins", value: $store.appearance.margins, range: 8...64, step: 1, suffix: " pt")
                adjustment("First-line indent", value: $store.appearance.paragraphIndent, range: 0...48, step: 1, suffix: " pt")
                Toggle("Hyphenation", isOn: $store.appearance.hyphenation)
            }
            Section("Theme") {
                Picker("Reading theme", selection: Binding(get: { store.theme }, set: { store.selectTheme($0) })) {
                    Text("System").tag("System")
                    ForEach(ReaderTheme.builtins + store.customThemes) { Text($0.name).tag($0.id) }
                }
                Button("Create a theme", systemImage: "paintpalette") { newTheme = true }
                if store.customThemes.contains(where: { $0.id == store.theme }) {
                    Button("Delete selected theme", role: .destructive) {
                        store.customThemes.removeAll { $0.id == store.theme }; store.selectTheme("System")
                    }
                }
            }
            Section("Follow narration") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack { Text("Focus line height"); Spacer(); Text("\(Int(store.appearance.focusHeight * 100))% from top").foregroundStyle(.secondary).monospacedDigit() }
                    Slider(value: $store.appearance.focusHeight, in: 0.2...0.8, step: 0.05)
                }
                Toggle("Highlight spoken word", isOn: $store.highlightWords)
                ColorPicker("Word highlight", selection: Binding(get: { store.highlightColor }, set: { store.setHighlightColor($0) }), supportsOpacity: false)
                Toggle("Keep screen awake", isOn: $store.keepAwake)
            }
            Section {
                Button("Soundscapes", systemImage: "waveform.path") { ambience = true }
                Label("Tap to pause or resume", systemImage: "hand.tap")
                Label("Swipe right to replay the paragraph", systemImage: "arrow.uturn.backward")
                Text("Swipe replay works while listening. Long-press a paragraph for bookmarks and Read from here.").font(.caption).foregroundStyle(.secondary)
            }
            Section { Button("Reset text layout") { let theme = store.theme; store.appearance = ReaderAppearance(); store.appearance.themeID = theme } }
        }
        .safeAreaInset(edge: .top, spacing: 0) { ReadingStylePreview().padding(.horizontal, 16).padding(.vertical, 10).background(.bar) }
        .navigationTitle("Reading options")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .fileImporter(isPresented: $fontImport, allowedContentTypes: [UTType(filenameExtension: "ttf") ?? .data, UTType(filenameExtension: "otf") ?? .data, UTType(filenameExtension: "ttc") ?? .data]) { result in
            switch result { case .success(let url): store.importFont(url); case .failure(let error): store.error = error.localizedDescription }
        }
        .sheet(isPresented: $newTheme) { ThemeEditorView() }
        .sheet(isPresented: $ambience) { SoundscapeView() }
        .alert("Reading options", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
    }
    private func adjustment(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(title); Spacer(); Text(String(format: "%g", value.wrappedValue) + suffix).monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: value, in: range, step: step).accessibilityLabel(title)
        }.padding(.vertical, 3)
    }
}

struct ReadingStylePreview: View {
    @EnvironmentObject var store: ReaderStore
    private let sample = "A quiet page, a little time. The story opens here, in a voice and a typeface that feel your own.\n\nEvery small adjustment makes room for the way you like to read."
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("LIVE PREVIEW").font(.caption2.weight(.medium)).tracking(1); Spacer(); Text(store.appearance.fontName).font(.caption2).lineLimit(1) }.foregroundStyle(store.pageText.opacity(0.6))
            ScrollView {
                #if os(iOS)
                VStack(alignment: .leading, spacing: store.appearance.paragraphSpacing) {
                    ForEach(sample.components(separatedBy: "\n\n"), id: \.self) { paragraph in
                        NarratedParagraph(text: paragraph, fontSize: store.fontSize, appearance: store.appearance, textColor: store.pageText,
                                          heading: false, highlight: nil, highlightColor: store.highlightColor, focusCharacter: nil, onLine: { _ in })
                            .padding(.vertical, 4)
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
