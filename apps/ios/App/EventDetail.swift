import SwiftUI

struct EventDetail: View {
  @EnvironmentObject var deck: Deck
  @EnvironmentObject var routes: Routes
  let event: Event
  @State var pre = 2
  @State var post = 10
  @State var feedback = ""
  @State private var showChannels = false
  func launch(_ c: Channel? = nil, _ add: Bool = false) {
    deck.play(deck.latest(event), source: c, add: add)
  }
  var body: some View {
    let game = deck.latest(event)
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text(event.league + "  /  " + event.coverage.rawValue.uppercased()).foregroundStyle(
          Color.sea)
        Text(game.label(deck.profile.spoilers)).font(.title.bold())
        Text(
          Date(timeIntervalSince1970: game.start),
          format: .dateTime.weekday().month().day().hour().minute())
        if game.board != nil {
          Text(
            (game.id.hasPrefix("nba:") ? "NBA schedule  •  " : "ESPN schedule  •  ")
              + game.liveBadge(deck.now)
          ).font(.caption.bold())
            .foregroundStyle(Color.sea)
          Label(
            game.networkLabel.isEmpty ? "Broadcaster not listed" : game.networkLabel,
            systemImage: "tv"
          )
          .font(.title3.bold())
        }
        if game.coverage != .demo && !deck.adding {
          PremiumButton(game: game)
        }
        if let match = deck.webMatch(game) {
          HStack {
            if match.available(deck.now) { WebFeedButton(match: match) }
            Text("EmbedSE • " + match.serverSummary).font(.caption).foregroundStyle(Color.sea)
          }
          Text(
            "Choose Servers in the player for individual or team feeds. Browser playback may include ads."
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        if !deck.candidates(game).isEmpty {
          HStack {
            Button("Watch Best Source") { launch() }.buttonStyle(DeckButton(primary: true))
            Button("Add to multiview") { launch(nil, true) }
          }
        } else {
          if deck.webFeed(game) == nil {
            Text(game.start > utc ? "Upcoming" : "No playable source available")
          } else {
            Text("No native feed matched for multiview").font(.caption)
          }
          if game.board != nil {
            Text(
              "SportsDeck checks your channels for this matchup. Local coverage and subscriptions vary."
            )
            .font(.caption).foregroundStyle(.secondary)
            let possible = deck.data.networkShortcuts(
              for: game, now: deck.now, blocked: deck.profile.blocked)
            if !possible.isEmpty {
              Button(
                showChannels
                  ? "Hide channels" : "Check channels (\(possible.count)) • Game unconfirmed"
              ) { showChannels.toggle() }
            }
            if showChannels {
              ForEach(possible) { channel in
                Button("Open " + channel.name + " • Game unconfirmed") {
                  deck.watch(channel: channel)
                }
              }
            }
          }
          HStack {
            Button(deck.busy ? "Checking…" : "Refresh sources") {
              Task { await deck.updateMatches() }
              Task { await deck.loadSchedules() }
              Task { await deck.refresh() }
            }.disabled(deck.busy)
            Button("Connect provider") { routes.open(.settings) }
          }
        }
        if let board = game.board, let destination = game.viewingPage {
          if let url = URL(string: destination) {
            Link(
              board.watch == nil
                ? "Official " + game.league + " viewing options" : "Watch on NBA.com",
              destination: url)
            Text("League pages may show scores. Access depends on your subscription and location.")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
        if event.coverage != .demo { CommunityButton(game: game) }
        HStack {
          ForEach(event.participants.isEmpty ? [event.league] : event.participants, id: \.self) {
            team in
            Button((deck.profile.favorites.contains(team) ? "★ " : "☆ ") + team) {
              deck.toggleFavorite(team)
            }
          }
          Button(deck.profile.reminders.contains(event.id) ? "Remove reminder" : "Remind me") {
            if !deck.profile.reminders.insert(event.id).inserted {
              deck.profile.reminders.remove(event.id)
            }
          }
        }
        ForEach(deck.options(event), id: \.0.id) { channel, rank in
          HStack {
            Button("\(channel.name) • \(String(describing:rank))") {
              if rank == .probable,
                let other = deck.data.events.first(where: {
                  $0.channel == channel.id && $0.current(utc)
                })
              {
                deck.profile.approved.insert(event.id + "/" + other.id)
              }
              launch(channel)
            }
            Button(deck.profile.preferred.contains(channel.id) ? "Preferred" : "Prefer this source")
            {
              if !deck.profile.preferred.insert(channel.id).inserted {
                deck.profile.preferred.remove(channel.id)
              }
            }
          }
        }
        if let program = deck.recordable(game),
          let hub = deck.hub
        {
          HStack {
            Button("Before • \(pre) min") { pre = (pre + 2) % 12 }
            Button("After • \(post) min") { post = (post + 5) % 65 }
            Button("Record on server") {
              Task {
                do {
                  try await hub.send(
                    "record", ["event": program.id, "pre": String(pre), "post": String(post)])
                  feedback = "Scheduled"
                } catch { feedback = "Check recorder capacity and access" }
              }
            }
          }
          Text(feedback)
        }

      }.padding(.horizontal, 22).padding(.vertical, 12)
    }
  }
}
