import SwiftUI

private struct PageSurface: UIViewRepresentable {
  let view: UIView
  func makeUIView(context: Context) -> UIView { view }
  func updateUIView(_ uiView: UIView, context: Context) {}
}
struct ExperimentalBrowser: View {
  @EnvironmentObject var deck: Deck
  @Environment(\.dismiss) var dismiss
  @State var address = ""
  @State var web: UIView?
  @State var note =
    "Open a trusted HTTPS video page. Use the companion if the page requires sign-in."
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(note).font(.caption)
      HStack {
        TextField("HTTPS video page", text: $address)
        Button("Open") {
          guard let u = mediaURL(address), let view = DeckBrowserCreate(u) else {
            note = "Browser unavailable here. Use Send to TV on your companion."
            return
          }
          web = view
          note = "Only direct HTTPS video can be passed to the player."
        }
        if let web {
          Button("Play video") {
            DeckBrowserVideo(web) { value in
              Task { @MainActor in
                guard let value, let url = mediaURL(value), url.scheme == "https" else {
                  note = "No compatible video found. Try the companion."
                  return
                }
                self.web = nil
                dismiss()
                try? await Task.sleep(for: .milliseconds(450))
                let id = UUID().uuidString
                deck.watch(
                  channel: Channel(
                    id: id, account: id, name: "Web video", guide: "", group: "Web", url: value))
              }
            }
          }
        }
        Button("Back") { dismiss() }
      }
      if let web { PageSurface(view: web).id(ObjectIdentifier(web)) }
    }.padding(50)
  }
}
