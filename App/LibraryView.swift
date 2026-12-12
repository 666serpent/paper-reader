import SwiftUI
import UniformTypeIdentifiers
import ReaderCore

struct RootView: View {
    @EnvironmentObject var store: ReaderStore
    @EnvironmentObject var player: SpeechPlayer
    private var showMiniPlayer: Bool { player.book.map { !$0.finished } == true && store.selectedBook == nil }
    private var tabs: some View {
        TabView {
            LibraryView().modifier(LegacyMiniPlayer()).tabItem { Label("Library", systemImage: "books.vertical.fill") }
            NavigationStack { VoiceList() }.modifier(LegacyMiniPlayer()).tabItem { Label("Voices", systemImage: "waveform") }
            NavigationStack { SettingsView() }.modifier(LegacyMiniPlayer()).tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
    @ViewBuilder private var tabLayout: some View {
        #if os(iOS)
        if #available(iOS 26.1, *) {
            tabs.tabViewBottomAccessory(isEnabled: showMiniPlayer) { ReaderMiniPlayer() }
        } else {
            tabs
        }
        #else
        tabs
        #endif
    }
    var body: some View {
        tabLayout
        .readerCover(isPresented: Binding(get: { store.selectedBook != nil }, set: { if !$0 { store.selectedBook = nil } })) {
            if let id = store.selectedBook { ReaderView(bookID: id) }
        }
        .alert("Something needs attention", isPresented: Binding(get: { (store.error != nil || player.error != nil) && store.selectedBook == nil }, set: { if !$0 { store.error = nil; player.error = nil } })) {
            Button("OK") { store.error = nil; player.error = nil }
        } message: { Text(store.error ?? player.error ?? "") }
    }
}

/// iOS owns the accessory's glass and placement above the tab bar. Legacy
/// systems inset the active tab's content, never the outer TabView itself.
private struct LegacyMiniPlayer: ViewModifier {
    @EnvironmentObject var store: ReaderStore
    @EnvironmentObject var player: SpeechPlayer
    @ViewBuilder func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 26.1, *) { content }
        else { legacy(content) }
        #else
        legacy(content)
        #endif
    }
    private func legacy(_ content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if let book = player.book, !book.finished, store.selectedBook == nil {
                ReaderMiniPlayer().readingGlass().padding(.horizontal, 12).padding(.bottom, 8)
            }
        }
    }
}

private struct ReaderMiniPlayer: View {
    @EnvironmentObject var store: ReaderStore
    @EnvironmentObject var player: SpeechPlayer
    var body: some View {
        if let book = player.book {
            HStack(spacing: 12) {
                Button { store.open(book.id) } label: {
                    HStack(spacing: 12) {
                        CoverView(book: book).frame(width: 28, height: 40).clipShape(RoundedRectangle(cornerRadius: 4))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(book.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(player.generating ? "Preparing voice…" : (player.chapter?.title ?? book.author)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(ReaderControlButtonStyle()).accessibilityLabel("Open \(book.title)")
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 52, height: 52).contentShape(Rectangle())
                }.buttonStyle(ReaderControlButtonStyle()).accessibilityLabel(player.playing ? "Pause" : "Play")
            }.padding(.horizontal, 16).padding(.vertical, 8)
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject var store: ReaderStore
    @EnvironmentObject var player: SpeechPlayer
    @ViewState private var query = ""
    @ViewState private var importSheet = false
    @ViewState private var textSheet = false
    @ViewState private var browserSheet = false
    @ViewState private var deleting: Book?
    @ViewState private var editing: Book?
    private var filtered: [Book] {
        store.books.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.author.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if query.isEmpty, let recent = store.books.filter({ $0.lastOpened != nil && !$0.finished }).max(by: { ($0.lastOpened ?? .distantPast) < ($1.lastOpened ?? .distantPast) }) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Continue reading").font(.title2.bold())
                            Button { store.open(recent.id) } label: {
                                HStack(spacing: 20) {
                                    CoverView(book: recent).frame(width: 88, height: 132).shadow(color: .black.opacity(0.14), radius: 8, y: 5)
                                    VStack(alignment: .leading, spacing: 9) {
                                        Text(recent.title).font(.title3.bold()).lineLimit(3)
                                        Text(recent.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                        ProgressView(value: recent.progress).tint(.accentColor)
                                        Text("\(Int(recent.progress * 100))% · Continue").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                                }.padding(18).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 20))
                            }.buttonStyle(.plain)
                        }
                    }
                    HStack {
                        Text("Your books").font(.title2.bold())
                        Spacer(); Text("\(filtered.count)").foregroundStyle(.secondary).font(.subheadline)
                    }
                    if filtered.isEmpty {
                        ContentUnavailableView(query.isEmpty ? "Your next chapter" : "No matching books", systemImage: "book.closed", description: Text(query.isEmpty ? "Add a book or paste some text to begin." : "Try another title or author."))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 210), spacing: 24)], alignment: .leading, spacing: 28) {
                        ForEach(filtered) { book in
                            Button { store.open(book.id) } label: {
                                VStack(alignment: .leading, spacing: 10) {
                                    CoverView(book: book).aspectRatio(0.67, contentMode: .fit).shadow(color: .black.opacity(0.15), radius: 10, y: 6)
                                    Text(book.title).font(.subheadline.weight(.semibold)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                                    Text(book.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    if book.finished {
                                        Label("Finished", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.secondary)
                                    } else if book.progress > 0 { ProgressView(value: book.progress).tint(.accentColor) }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).contextMenu {
                                Button(book.finished ? "Read again" : "Read", systemImage: "book") { store.open(book.id) }
                                Button("Edit details", systemImage: "pencil") { editing = book }
                                Button("Delete book", systemImage: "trash", role: .destructive) { deleting = book }
                            }
                        }
                    }
                    Text("Your library. Your pace.").font(.footnote).foregroundStyle(.tertiary).frame(maxWidth: .infinity).padding(.top, 16)
                }.padding(22)
            }
            .navigationTitle("Library")
            .searchable(text: $query, prompt: "Title or author")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Import a file", systemImage: "doc.badge.plus") { importSheet = true }
                        Button("Write or paste text", systemImage: "text.cursor") { textSheet = true }
                        Button("Online library", systemImage: "globe") { browserSheet = true }
                    } label: { Image(systemName: "plus").accessibilityLabel("Add a book") }
                }
            }
            .overlay { if store.importing { ProgressView("Adding to your library…").padding(24).readingGlass() } }
            .fileImporter(isPresented: $importSheet, allowedContentTypes: [.epub, .pdf, .plainText, .html, .rtf, UTType(filenameExtension: "md") ?? .text, UTType(filenameExtension: "docx") ?? .data]) { result in
                switch result { case .success(let url): Task { await store.importFile(url) }; case .failure(let error): store.error = error.localizedDescription }
            }
            .sheet(isPresented: $textSheet) { TextImportView() }
            .sheet(isPresented: $browserSheet) { OnlineLibraryView() }
            .sheet(item: $editing) { BookDetailsEditor(book: $0) }
            .confirmationDialog("Delete \(deleting?.title ?? "book")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Delete book", role: .destructive) { if let book = deleting { if player.bookID == book.id { player.stop(); player.bookID = nil }; store.delete(book.id) }; deleting = nil }
            } message: { Text("This removes the imported copy and its reading progress from Paper.") }
        }
    }
}

struct CoverView: View {
    @EnvironmentObject var store: ReaderStore
    let book: Book
    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let name = book.cover, let url = store.asset(book, name), let data = try? Data(contentsOf: url), let image = platformImage(data) {
                    image.resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
                } else {
                    LinearGradient(colors: [Color(red: 0.29, green: 0.28, blue: 0.26), Color(red: 0.12, green: 0.12, blue: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    VStack(spacing: geo.size.height * 0.05) {
                        Spacer()
                        Image(systemName: "book.pages").font(.system(size: geo.size.width * 0.22, weight: .ultraLight))
                        Rectangle().frame(width: geo.size.width * 0.24, height: 1).opacity(0.5)
                        Text(book.title).font(.system(size: geo.size.width * 0.115, weight: .medium, design: .serif)).multilineTextAlignment(.center).lineLimit(5).minimumScaleFactor(0.5)
                        Spacer()
                        Text(book.author.uppercased()).font(.system(size: geo.size.width * 0.05, weight: .medium)).tracking(1).lineLimit(1)
                    }.foregroundStyle(Color(red: 0.92, green: 0.87, blue: 0.73)).padding(geo.size.width * 0.12)
                    HStack(spacing: 0) { Color.white.opacity(0.05).frame(width: 3); Color.black.opacity(0.13).frame(width: 3); Spacer() }
                }
            }.clipShape(RoundedRectangle(cornerRadius: 5))
        }.accessibilityLabel("Cover of \(book.title)")
    }
}

func platformImage(_ data: Data) -> Image? {
    #if os(iOS)
    return UIImage(data: data).map { Image(uiImage: $0) }
    #else
    return NSImage(data: data).map { Image(nsImage: $0) }
    #endif
}

struct TextImportView: View {
    @EnvironmentObject var store: ReaderStore
    @Environment(\.dismiss) var dismiss
    @ViewState private var title = ""
    @ViewState private var text = ""
    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title)
                Section("Your text") { TextEditor(text: $text).frame(minHeight: 300).font(.body) }
            }
            .navigationTitle("Add text")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { dismiss(); Task { try? await Task.sleep(nanoseconds: 400_000_000); store.addText(title: title, text: text) } }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
    }
}

struct BookDetailsEditor: View {
    @EnvironmentObject var store: ReaderStore
    @Environment(\.dismiss) private var dismiss
    let book: Book
    @ViewState private var title = ""
    @ViewState private var author = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("In your library") { TextField("Title", text: $title); TextField("Author", text: $author) }
                Section { Text("Changes apply to this library record. The book’s text and your reading position stay intact.").font(.footnote).foregroundStyle(.secondary) }
            }.navigationTitle("Book details")
                .onAppear { title = book.title; author = book.author }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { store.editMetadata(book.id, title: title, author: author); dismiss() }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
                }
        }
    }
}
