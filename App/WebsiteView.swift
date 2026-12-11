import SwiftUI
import WebKit
import ReaderCore

struct WebsiteView: View {
    var source: OnlineSource? = nil
    @EnvironmentObject var store: ReaderStore
    @Environment(\.dismiss) var dismiss
    @AppStorage("customWebsite") private var address = ""
    @ViewState private var url: URL?
    @ViewState private var error: String?
    @ViewState private var status = ""
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let url {
                    WebsiteBrowser(url: url, mirrors: Array((source?.urls ?? []).dropFirst()), status: $status, failure: { error = $0 }, downloaded: { file in
                        dismiss()
                        Task { try? await Task.sleep(nanoseconds: 400_000_000); await store.importFile(file); try? FileManager.default.removeItem(at: file) }
                    }).id(url)
                    if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary).padding(10) }
                } else {
                    Form {
                        Section {
                            TextField("https://example.com", text: $address)
                                #if os(iOS)
                                .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                                #endif
                            Button("Open website", systemImage: "globe") {
                                let raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard let candidate = URL(string: raw), candidate.scheme?.lowercased() == "https", candidate.host != nil else { error = "Enter a complete HTTPS website address."; return }
                                url = candidate
                            }
                        } header: { Text("Your website") } footer: { Text("Browse a source you choose and download an EPUB or PDF. The file is imported into your library. Login, waiting pages, and any site checks are handled by the website.") }
                        Section { Text("Website browsing needs a connection. Imported books and all speech work offline.").foregroundStyle(.secondary) }
                    }
                }
            }
            .navigationTitle(source?.name ?? url?.host ?? "Open a website")
            .onAppear {
                if let source, url == nil { address = source.address; url = source.urls.first }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                if url != nil { ToolbarItem(placement: .primaryAction) { Button("Change website") { url = nil } } }
            }
            .alert("Website", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") { error = nil } } message: { Text(error ?? "") }
        }
    }
}

private struct BrowserContent {
    let url: URL
    let status: Binding<String>
    let failure: (String) -> Void
    let downloaded: (URL) -> Void
    func make(_ coordinator: BrowserCoordinator) -> WKWebView {
        let web = WKWebView(frame: .zero)
        web.navigationDelegate = coordinator; web.uiDelegate = coordinator
        web.allowsBackForwardNavigationGestures = true
        web.load(URLRequest(url: url))
        return web
    }
}

#if os(iOS)
struct WebsiteBrowser: UIViewRepresentable {
    let url: URL; let mirrors: [URL]; @Binding var status: String; let failure: (String) -> Void; let downloaded: (URL) -> Void
    func makeCoordinator() -> BrowserCoordinator { BrowserCoordinator(primary: url, mirrors: mirrors, status: $status, failure: failure, downloaded: downloaded) }
    func makeUIView(context: Context) -> WKWebView { BrowserContent(url: url, status: $status, failure: failure, downloaded: downloaded).make(context.coordinator) }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
#else
struct WebsiteBrowser: NSViewRepresentable {
    let url: URL; let mirrors: [URL]; @Binding var status: String; let failure: (String) -> Void; let downloaded: (URL) -> Void
    func makeCoordinator() -> BrowserCoordinator { BrowserCoordinator(primary: url, mirrors: mirrors, status: $status, failure: failure, downloaded: downloaded) }
    func makeNSView(context: Context) -> WKWebView { BrowserContent(url: url, status: $status, failure: failure, downloaded: downloaded).make(context.coordinator) }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#endif

final class BrowserCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    let status: Binding<String>
    let failure: (String) -> Void
    let downloaded: (URL) -> Void
    private var destinations: [ObjectIdentifier: URL] = [:]
    private var mirrors: [URL]
    private let hosts: Set<String>
    init(primary: URL, mirrors: [URL], status: Binding<String>, failure: @escaping (String) -> Void, downloaded: @escaping (URL) -> Void) {
        self.status = status; self.failure = failure; self.downloaded = downloaded
        self.mirrors = mirrors; self.hosts = Set(([primary] + mirrors).compactMap(\.host))
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let scheme = action.request.url?.scheme?.lowercased(), ["https", "http", "about", "blob"].contains(scheme) else { decisionHandler(.cancel); return }
        decisionHandler(action.shouldPerformDownload ? .download : .allow)
    }
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let type = response.response.mimeType ?? ""
        if ["application/epub+zip", "application/pdf", "application/octet-stream"].contains(type) || !response.canShowMIMEType { decisionHandler(.download) }
        else { decisionHandler(.allow) }
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        guard response.expectedContentLength < 200_000_000 else { completionHandler(nil); failure("This file exceeds the 200 MB import limit."); return }
        var ext = (suggestedFilename as NSString).pathExtension.lowercased()
        if ext.isEmpty { ext = response.mimeType == "application/epub+zip" ? "epub" : response.mimeType == "application/pdf" ? "pdf" : "txt" }
        guard ["epub", "pdf", "txt", "md", "html", "rtf", "docx"].contains(ext) else { completionHandler(nil); failure("This download is not a supported book or document."); return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("StillDownloads")
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) } catch { completionHandler(nil); failure(error.localizedDescription); return }
        let originalName = (suggestedFilename as NSString).lastPathComponent
        let name = (originalName as NSString).pathExtension.isEmpty ? originalName + "." + ext : originalName
        let destination = directory.appendingPathComponent(UUID().uuidString + "-" + (name.isEmpty ? "Book." + ext : name))
        destinations[ObjectIdentifier(download)] = destination; status.wrappedValue = "Downloading book…"; completionHandler(destination)
    }
    func downloadDidFinish(_ download: WKDownload) {
        status.wrappedValue = ""
        if let file = destinations.removeValue(forKey: ObjectIdentifier(download)) { downloaded(file) }
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        status.wrappedValue = ""
        if let file = destinations.removeValue(forKey: ObjectIdentifier(download)) { try? FileManager.default.removeItem(at: file) }
        failure(error.localizedDescription)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { status.wrappedValue = webView.url?.host ?? "" }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let error = error as NSError
        guard error.code != NSURLErrorCancelled else { return }
        let failed = (error.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? webView.url
        if let host = failed?.host, hosts.contains(host), !mirrors.isEmpty {
            let mirror = mirrors.removeFirst()
            var target = URLComponents(url: mirror, resolvingAgainstBaseURL: false)
            if let failed, failed.path != "/" && !failed.path.isEmpty { target?.path = failed.path; target?.percentEncodedQuery = URLComponents(url: failed, resolvingAgainstBaseURL: false)?.percentEncodedQuery }
            if let url = target?.url { status.wrappedValue = "Trying \(url.host ?? "mirror")…"; webView.load(URLRequest(url: url)); return }
        }
        failure(error.localizedDescription)
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }; return nil
    }
}
