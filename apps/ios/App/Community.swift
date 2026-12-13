import SwiftUI

private let directoryAddress = "https://sportsurge.net/"

struct CommunityButton: View {
  @EnvironmentObject var routes: Routes
  var game: Event? = nil
  var redZone = false
  var body: some View {
    Button {
      routes.open(.community(game, redZone))
    } label: {
      Label("Community links", systemImage: "link")
    }.accessibilityIdentifier("Community links")
  }
}

private struct CommunityPage: Decodable {
  let status: String
  let channels: [Channel]
}

struct CommunityPicker: View {
  @EnvironmentObject var deck: Deck
  @EnvironmentObject var routes: Routes
  let game: Event?
  let redZone: Bool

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
  var body: some View {
    let filtered = matches
    let available = showAll ? rows : filtered
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        if !root {
          Button("Previous directory") {
            stack.removeLast()
            results = []
            note = ""
            showAll = false
          }
        }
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
          Button("Try this page with the web resolver") { deck.watch(channel: parent) }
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
              deck.watch(channel: row)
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
          HStack {
            Button("Open in SportsDeck") { routes.open(.browser(directoryAddress)) }
            Link("Open in Safari", destination: URL(string: directoryAddress)!)
          }
          Text("In the companion, choose Add source → Community directory to paste links.").font(
            .caption)
        }
      }.padding(20)
    }
    .task(id: stack.last?.id) { await load(stack.last) }
  }
}
