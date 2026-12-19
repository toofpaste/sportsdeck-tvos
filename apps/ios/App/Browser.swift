import SwiftUI
import WebKit

private struct PageSurface: UIViewRepresentable {
  let view: WKWebView
  func makeUIView(context: Context) -> WKWebView { view }
  func updateUIView(_ uiView: WKWebView, context: Context) {}
  static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
    uiView.stopLoading()
    uiView.pauseAllMediaPlayback()
  }
}

struct VideoBrowser: View {
  @EnvironmentObject var deck: Deck
  @State var address: String
  @State private var web: WKWebView?
  @State private var note =
    "Open a trusted HTTPS video page. Direct video links can play in SportsDeck."
  @FocusState private var editing: Bool

  func loadPage() {
    editing = false
    guard let url = mediaURL(address.clean), url.scheme == "https" else {
      note = "Enter a valid HTTPS address."
      return
    }
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.allowsInlineMediaPlayback = true
    configuration.allowsPictureInPictureMediaPlayback = true
    let page = WKWebView(frame: .zero, configuration: configuration)
    page.allowsBackForwardNavigationGestures = true
    page.load(URLRequest(url: url))
    note = ""
    web = page
  }

  func play(_ page: WKWebView) async {
    let result = try? await page.evaluateJavaScript(
      "document.querySelector('video')?.currentSrc || ''")
    guard page === web else { return }
    guard let value = result as? String, let url = mediaURL(value), url.scheme == "https" else {
      note = "No direct HTTPS video found. Try the companion."
      return
    }
    await page.pauseAllMediaPlayback()
    let id = UUID().uuidString
    deck.watch(
      channel: Channel(id: id, account: id, name: "Web video", guide: "", group: "Web", url: value))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        TextField("HTTPS video page", text: $address)
          .focused($editing).textInputAutocapitalization(.never).autocorrectionDisabled()
          .keyboardType(.URL).submitLabel(.go).onSubmit { loadPage() }
        Button("Open") { loadPage() }
        if let web {
          Button("Play video") { Task { await play(web) } }
        }
      }
      if !note.isEmpty { Text(note).font(.caption) }
      if let web { PageSurface(view: web).id(ObjectIdentifier(web)) }
    }.padding(.horizontal, 14).onAppear { if !address.isEmpty && web == nil { loadPage() } }
  }
}
