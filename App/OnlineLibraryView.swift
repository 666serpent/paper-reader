import SwiftUI
import ReaderCore

struct OnlineLibraryView: View {
    @EnvironmentObject var store: ReaderStore
    @Environment(\.dismiss) private var dismiss
    @ViewState private var add = false
    @ViewState private var edit: OnlineSource?
    @ViewState private var website: OnlineSource?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.onlineSources) { source in
                        HStack(spacing: 14) {
                            if source.kind == .opds, let url = source.urls.first {
                                NavigationLink { CatalogView(source: source, address: url) } label: { sourceLabel(source) }
                            } else {
                                Button { website = source } label: { sourceLabel(source) }.buttonStyle(.plain)
                            }
                            Button { edit = source } label: { Image(systemName: "ellipsis.circle").frame(width: 36, height: 40) }.buttonStyle(.borderless).accessibilityLabel("Edit \(source.name)")
                        }
                    }.onDelete { offsets in store.onlineSources.remove(atOffsets: offsets) }
                } header: { Text("Your sources") } footer: { Text("OPDS catalogs open as native book lists. Websites keep their own search and download pages. Downloads are added to your offline library.") }
                Section { Button("Add a source", systemImage: "plus") { add = true } }
            }.navigationTitle("Online library")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .sheet(isPresented: $add) { SourceEditorView(source: nil) }
                .sheet(item: $edit) { SourceEditorView(source: $0) }
                .sheet(item: $website) { WebsiteView(source: $0) }
        }
    }
    private func sourceLabel(_ source: OnlineSource) -> some View {
        HStack(spacing: 14) {
            Image(systemName: source.kind == .opds ? "books.vertical" : "globe").font(.title3).frame(width: 30)
            VStack(alignment: .leading, spacing: 4) { Text(source.name).foregroundStyle(.primary); Text(source.urls.first?.host ?? source.address).font(.caption).foregroundStyle(.secondary) }
        }.padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SourceEditorView: View {
    @EnvironmentObject var store: ReaderStore
    @Environment(\.dismiss) private var dismiss
    let source: OnlineSource?
    @ViewState private var name = ""
    @ViewState private var address = ""
    @ViewState private var mirrors = ""
    @ViewState private var kind = OnlineSource.Kind.website
    @ViewState private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("Type", selection: $kind) { Text("Website").tag(OnlineSource.Kind.website); Text("OPDS catalog").tag(OnlineSource.Kind.opds) }
                TextField("https://…", text: $address)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                    #endif
                Section { TextEditor(text: $mirrors).frame(minHeight: 100).font(.callout.monospaced()) } header: { Text("Backup mirrors") } footer: { Text("One HTTPS base address per line. The website tries these in order if its host is unavailable. Edit the primary address whenever a source moves.") }
            }.navigationTitle(source == nil ? "Add source" : "Edit source")
                .onAppear { if let source { name = source.name; address = source.address; mirrors = source.mirrors.joined(separator: "\n"); kind = source.kind } }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
                }
                .alert("Source", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") { error = nil } } message: { Text(error ?? "") }
        }
    }
    private func save() {
        let backups = mirrors.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let url = OnlineSource.validURL(address), backups.allSatisfy({ OnlineSource.validURL($0) != nil }) else { error = "Use complete HTTPS addresses without credentials."; return }
        var value = source ?? OnlineSource(name: name, address: url.absoluteString)
        value.name = name.trimmingCharacters(in: .whitespacesAndNewlines); value.address = url.absoluteString; value.kind = kind; value.mirrors = Array(NSOrderedSet(array: backups)) as? [String] ?? backups
        if let index = store.onlineSources.firstIndex(where: { $0.id == value.id }) { store.onlineSources[index] = value } else { store.onlineSources.append(value) }
        dismiss()
    }
}

struct CatalogView: View {
    @EnvironmentObject var store: ReaderStore
    let source: OnlineSource
    let address: URL
    @ViewState private var page: CatalogPage?
    @ViewState private var query = ""
    @ViewState private var loading = false
    @ViewState private var downloading: String?
    @ViewState private var error: String?
    @ViewState private var browser = false
    @ViewState private var pageURL: URL?
    var body: some View {
        List {
            if loading { ProgressView("Loading catalog…") }
            if let error {
                Section { Text(error).foregroundStyle(.secondary); Button("Try again") { Task { await load(address) } }; Button("Open website instead") { browser = true } }
            }
            if let page {
                ForEach(Array(page.entries.enumerated()), id: \.offset) { _, entry in
                    if let file = entry.download(base: pageURL ?? address) {
                        Button { Task { await download(file, title: entry.id) } } label: {
                            HStack(spacing: 12) { entryLabel(entry); Spacer(); if downloading == entry.id { ProgressView() } else { Image(systemName: "arrow.down.circle") } }
                        }.buttonStyle(.plain).disabled(downloading != nil)
                    } else if let next = entry.navigation(base: pageURL ?? address) {
                        NavigationLink { CatalogView(source: source, address: next) } label: { entryLabel(entry) }
                    }
                }
                if let next = page.next(base: pageURL ?? address) { Button("Next page", systemImage: "arrow.right") { Task { await load(next) } } }
            }
        }.navigationTitle(page?.title ?? source.name)
            .searchable(text: $query, prompt: "Search catalog")
            .onSubmit(of: .search) { Task { await search() } }
            .task { await load(address) }
            .sheet(isPresented: $browser) { WebsiteView(source: source) }
    }
    private func entryLabel(_ entry: CatalogEntry) -> some View {
        HStack(spacing: 12) {
            if let cover = entry.cover(base: pageURL ?? address) {
                AsyncImage(url: cover) { image in image.resizable().scaledToFit() } placeholder: { Image(systemName: "book.closed").foregroundStyle(.secondary) }.frame(width: 36, height: 52)
            }
            VStack(alignment: .leading, spacing: 4) { Text(entry.title).foregroundStyle(.primary).lineLimit(3); if !entry.author.isEmpty { Text(entry.author).font(.caption).foregroundStyle(.secondary).lineLimit(2) } }
        }.padding(.vertical, 4)
    }
    private func load(_ url: URL) async {
        loading = true; error = nil; defer { loading = false }
        do {
            var request = URLRequest(url: url); request.timeoutInterval = 25
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode), let final = response.url, final.scheme == "https" else { throw URLError(.badServerResponse) }
            page = try CatalogParser.parse(data, base: final); pageURL = final
        } catch { self.error = error.localizedDescription }
    }
    private func search() async {
        guard let template = page?.searchTemplate else { error = "This catalog does not advertise a search endpoint."; return }
        let base = pageURL ?? address
        if let url = CatalogParser.searchURL(template: template, query: query, base: base), template.contains("{") { await load(url); return }
        do {
            guard let description = CatalogParser.resolve(template, base: base) else { throw URLError(.badURL) }
            let (data, _) = try await URLSession.shared.data(from: description)
            guard let search = CatalogParser.openSearchTemplate(data), let url = CatalogParser.searchURL(template: search, query: query, base: description) else { throw URLError(.cannotParseResponse) }
            await load(url)
        } catch { self.error = error.localizedDescription }
    }
    private func download(_ url: URL, title: String) async {
        downloading = title; error = nil; defer { downloading = nil }
        do {
            let (file, response) = try await URLSession.shared.download(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            let suffix = (response.suggestedFilename as NSString?)?.pathExtension ?? url.pathExtension
            guard ["epub", "pdf", "txt", "md", "html", "rtf", "docx"].contains(suffix.lowercased()) else { throw NSError(domain: "Still", code: 1, userInfo: [NSLocalizedDescriptionKey: "This link needs its website download flow. Use Open website instead."]) }
            let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(suffix)
            try FileManager.default.moveItem(at: file, to: target)
            defer { try? FileManager.default.removeItem(at: target) }
            await store.importFile(target)
        } catch { self.error = error.localizedDescription }
    }
}
