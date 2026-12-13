import SwiftUI

private struct PageSurface: UIViewRepresentable {
  let view: UIView
  func makeUIView(context: Context) -> UIView { view }
  func updateUIView(_ uiView: UIView, context: Context) {}
}
struct ExperimentalBrowser: View {
  @EnvironmentObject var deck: Deck
  @Environment(\.dismiss) var dismiss
  var onVideo: ((Channel) -> Void)?
  @State var address: String
  init(address: String = "", onVideo: ((Channel) -> Void)? = nil) {
    self._address = State(initialValue: address)
    self.onVideo = onVideo
  }
  func loadPage() {
    guard let u = mediaURL(address), let view = DeckBrowserCreate(u) else {
      note = "Browser unavailable here. Use the companion on your phone."
      return
    }
    web = view
    note = "Only direct HTTPS video can be passed to the player."
  }
  @State var web: UIView?
  @State var note =
    "Open a trusted HTTPS video page. Use the companion if the page requires sign-in."
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(note).font(.caption)
      HStack {
        TextField("HTTPS video page", text: $address)
        Button("Open") { loadPage() }
        if let web {
          Button("Play video") {
            DeckBrowserVideo(web) { value in
              Task { @MainActor in
                guard let value, let url = mediaURL(value), url.scheme == "https" else {
                  note = "No compatible video found. Try the companion."
                  return
                }
                self.web = nil
                let id = UUID().uuidString
                let channel = Channel(
                  id: id, account: id, name: "Web video", guide: "", group: "Web", url: value)
                if let onVideo {
                  onVideo(channel)
                } else {
                  dismiss()
                  try? await Task.sleep(for: .milliseconds(450))
                  deck.watch(channel: channel)
                }
              }
            }
          }
        }
        Button("Back") { dismiss() }
      }
      if let web { PageSurface(view: web).id(ObjectIdentifier(web)) }
    }.padding(50).onAppear { if !address.isEmpty && web == nil { loadPage() } }
  }
}
