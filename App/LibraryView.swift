import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import ReaderCore

struct RootView: View {
    @EnvironmentObject var store: ReaderStore
    private var tabs: some View {
        TabView {
            LibraryView().tabItem { Label("Library", systemImage: "books.vertical.fill") }
            NavigationStack { VoiceList() }.tabItem { Label("Voices", systemImage: "waveform") }
            NavigationStack { SettingsView() }.tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
    var body: some View {
        tabs
        .readerCover(isPresented: Binding(get: { store.selectedBook != nil }, set: { if !$0 { store.selectedBook = nil } })) {
            if let id = store.selectedBook { ReaderView(bookID: id) }
        }
        .modifier(ProblemAlert())
    }
}

/// Observes the player in place of RootView, whose reader would otherwise be
/// handed over anew with every paragraph.
private struct ProblemAlert: ViewModifier {
    @EnvironmentObject var store: ReaderStore
    @EnvironmentObject var player: SpeechPlayer
    func body(content: Content) -> some View {
        content
        .alert("Something needs attention", isPresented: Binding(get: { (store.error != nil || player.error != nil) && store.selectedBook == nil }, set: { if !$0 { store.error = nil; player.error = nil } })) {
            Button("OK") { store.error = nil; player.error = nil }
        } message: { Text(store.error ?? player.error ?? "") }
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
    @Environment(\.displayScale) private var displayScale
    let book: Book
    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let name = book.cover, let url = store.asset(book, name),
                   let image = StoredPicture.image(url, covering: CGSize(width: geo.size.width * displayScale, height: geo.size.height * displayScale)) {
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

/// Pictures decoded once, at the size they are shown. The original files would
/// otherwise be read and decoded again whenever a view is evaluated.
@MainActor enum StoredPicture {
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>(); cache.totalCostLimit = 64 * 1_024 * 1_024; return cache
    }()
    /// - Parameter pixels: the area the decoded picture has to cover.
    static func image(_ url: URL, covering pixels: CGSize) -> Image? {
        let key = "\(Int(pixels.width))x\(Int(pixels.height))|\(url.path)" as NSString
        if let picture = cache.object(forKey: key) { return Image(picture, scale: 1, label: Text("Picture")) }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              var width = properties[kCGImagePropertyPixelWidth] as? Double,
              var height = properties[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0 else { return nil }
        if (properties[kCGImagePropertyOrientation] as? Int ?? 1) > 4 { swap(&width, &height) }
        let scale = min(1, max(pixels.width / width, pixels.height / height))
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true,
                                        kCGImageSourceThumbnailMaxPixelSize: Int(max(1, max(width, height) * scale).rounded(.up))]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        cache.setObject(picture, forKey: key, cost: picture.bytesPerRow * picture.height)
        return Image(picture, scale: 1, label: Text("Picture"))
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
