import SwiftUI

private let directoryAddress = "https://sportsurge.net/"

struct CommunityButton: View {
  @EnvironmentObject var deck: Deck
  @Environment(\.dismiss) private var dismiss
  @State private var open = false
  var game: Event? = nil
  var redZone = false
  var body: some View {
    Button {
      open = true
    } label: {
      Label("Community links", systemImage: "link")
    }
    .accessibilityIdentifier("Community links")
    .sheet(isPresented: $open) {
      CommunityPicker(game: game, redZone: redZone) { source in
        open = false
        Task { @MainActor in
          try? await Task.sleep(for: .milliseconds(400))
          if game != nil || redZone {
            dismiss()
            try? await Task.sleep(for: .milliseconds(400))
          }
          deck.watch(channel: source)
        }
      }
    }
  }
}

private struct CommunityPage: Decodable {
  let status: String
  let channels: [Channel]
}

private struct CommunityPicker: View {
  @EnvironmentObject var deck: Deck
  @Environment(\.dismiss) var dismiss
  let game: Event?
  let redZone: Bool
  let choose: (Channel) -> Void
  @State private var browser = false
  @State private var stack: [Channel] = []
  @State private var results: [Channel] = []
  @State private var note = ""
  @State private var showAll = false
  @State private var busy = false
  private var root: Bool { stack.isEmpty }
  private var rows: [Channel] {
    let saved = root ? deck.data.channels.filter(\.community) : []
    return saved + results
  }
  private var matches: [Channel] {
    if !root || (game == nil && !redZone) { return rows }
    return rows.filter { row in
      if redZone {
        return row.name.norm.replacingOccurrences(of: "red zone", with: "redzone").contains(
          "redzone")
      }
      return game?.mentionsBothSides(row.name) == true
    }
  }
  func load(_ parent: Channel?) async {
    guard let hub = deck.hub else {
      note = "Pair the Windows companion to scan listings or import links."
      return
    }
    busy = true
    defer { if !Task.isCancelled { busy = false } }
    do {
      let reply: CommunityPage = try await hub.call("community", ["id": parent?.id ?? ""])
      guard !Task.isCancelled else { return }
      results = reply.channels
      switch reply.status {
      case "blocked":
        note =
          "Site requires browser access. Open it on your phone and import links in the companion."
      case "empty": note = "No readable links. The page may require a browser."
      case "ok": note = ""
      default: note = "Directory unavailable. Saved sources remain available."
      }
    } catch {
      if !Task.isCancelled {
        note = "Couldn’t read the directory. Check the companion connection and version."
      }
    }
  }
  func back() {
    if root {
      dismiss()
    } else {
      stack.removeLast()
      results = []
      note = ""
      showAll = false
    }
  }
  var body: some View {
    let filtered = matches
    let available = showAll ? rows : filtered
    ScrollView {
      VStack(alignment: .leading, spacing: 26) {
        Text("Community links").font(.title.bold())
        Text(
          stack.last?.group
            ?? (redZone ? "NFL RedZone" : game?.label(deck.profile.spoilers) ?? "Sportsurge")
        ).foregroundStyle(Color.sea)
        Text("Unverified sources • Select a feed to try it. Pages may include ads or spoilers.")
          .font(.caption)
        if busy { ProgressView("Checking listings…") }
        if !note.isEmpty { Text(note).font(.body) }
        if root && !busy && filtered.isEmpty && (game != nil || redZone) {
          Text("No matching community links").font(.headline)
        }
        if let parent = stack.last {
          Button("Try this page with the web resolver") { choose(parent) }
        }
        if root && filtered.count < rows.count {
          Button(showAll ? "Show matching links" : "Browse all links (\(rows.count))") {
            showAll.toggle()
          }
        }
        ForEach(available) { row in
          let page = row.kind == "directory"
          Button {
            if page && stack.count < 3 {
              results = []
              note = ""
              stack.append(row)
            } else {
              choose(row)
            }
          } label: {
            HStack {
              Label(
                row.communityTitle(deck.profile.spoilers), systemImage: page ? "globe" : "play.fill"
              )
              .lineLimit(1).minimumScaleFactor(0.72)
              Spacer()
              Text(page ? (stack.count < 3 ? "Inspect page" : "Try page") : "Try feed").font(
                .caption)
            }
          }
        }
        if root {
          HStack(spacing: 40) {
            QR(address: directoryAddress)
            VStack(alignment: .leading, spacing: 16) {
              Text("sportsurge.net").font(.headline)
              Text(
                "Scan with your phone. In the companion, choose Add source → Community directory to paste one or more links."
              ).font(.caption)
              Button("Open on Apple TV • Experimental") { browser = true }
            }
          }
        }
        Button("Back") { back() }
      }.padding(60)
    }
    .task(id: stack.last?.id) { await load(stack.last) }
    .onExitCommand { back() }
    .sheet(isPresented: $browser) {
      ExperimentalBrowser(
        address: directoryAddress,
        onVideo: { channel in
          browser = false
          Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            choose(channel)
          }
        })
    }
  }
}
