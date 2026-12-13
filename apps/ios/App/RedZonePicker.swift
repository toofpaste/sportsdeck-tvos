import SwiftUI

struct RedZoneButton: View {
  @EnvironmentObject var deck: Deck
  @EnvironmentObject var routes: Routes
  var home = false
  var body: some View {
    let start = RedZone.kickoff(deck.scheduledGames, now: deck.now)
    let live = deck.webZone != nil || deck.redZone.contains { $0.program != nil }
    if !home || live || start != nil {
      Button {
        routes.open(.redZone)
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "football.fill").foregroundStyle(Color.ember)
          Text("NFL RedZone").bold()
          if live {
            Text("On now")
          } else if let start {
            Text("Sunday games").font(.caption)
            Text(Date(timeIntervalSince1970: start), style: .time).font(.caption)
          }
          Spacer()
          Text(deck.redZone.isEmpty && deck.webZone == nil ? "Where to watch" : "Choose feed").font(
            .caption)
          Image(systemName: "chevron.right")
        }.lineLimit(1).minimumScaleFactor(0.8)
      }.accessibilityIdentifier("redzone")
    }
  }
}

struct RedZonePicker: View {
  @EnvironmentObject var deck: Deck
  @EnvironmentObject var routes: Routes
  @State private var url = ""
  @State private var entering = false
  func start(_ channel: Channel, _ program: Event?, add: Bool) {
    guard let feed = deck.redZone.first(where: { $0.channel.id == channel.id }),
      feed.program?.id == program?.id
    else {
      deck.notice = "RedZone guide changed • choose a feed again"
      return
    }
    let event =
      feed.program
      ?? Event(
        id: "channel/" + channel.id, title: "NFL RedZone", league: "NFL",
        start: utc, end: utc + 86400, channel: channel.id, coverage: .whiparound)
    deck.play(event, source: feed.channel, add: add)
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {

        Text("Sunday afternoon • Whip-around coverage").foregroundStyle(Color.sea)
        if !deck.adding { PremiumButton(redZone: true) }
        if let zone = deck.webZone {
          WebFeedButton(match: zone)
          Text("NFL RedZone • " + zone.serverSummary).font(.caption)
        }
        if deck.redZone.isEmpty && deck.webZone == nil {
          Text("No RedZone feed connected").font(.title3.bold())
          Text(
            "Connect a TV playlist or compatible stream that includes NFL RedZone. SportsDeck finds the channel by name, guide ID or current program."
          ).font(.body)
        }
        ForEach(deck.redZone, id: \.channel.id) { feed in
          VStack(alignment: .leading, spacing: 20) {
            Text(
              feed.channel.name
                + (feed.program == nil ? " • Schedule unconfirmed" : " • In the guide now"))
            HStack {
              Button("Watch RedZone") { start(feed.channel, feed.program, add: false) }
              Button("Add to multiview") { start(feed.channel, feed.program, add: true) }
            }
          }
        }
        Link(
          "NFL+ Premium and TV providers", destination: URL(string: "https://www.nfl.com/redzone")!)
        Text("Subscription and location restrictions apply. Use the NFL app for NFL+ playback.")
          .font(.caption)
        CommunityButton(redZone: true)
        if entering {
          SecureField("Your authorized HTTPS stream URL", text: $url).textInputAutocapitalization(
            .never
          ).keyboardType(.URL)
          Button("Save NFL RedZone") {
            let feed = Source(name: "NFL RedZone", kind: "Stream", url: url.clean)
            url = ""
            entering = false
            Task { await deck.updateSources(deck.sources + [feed]) }
          }.disabled(mediaURL(url.clean)?.scheme != "https")
        }
        HStack {
          Button("Add feed") { entering.toggle() }
          Button("Connect provider") { routes.open(.settings) }
          Button("Refresh sources") {
            Task { await deck.updateMatches() }
            Task { await deck.refresh() }
          }.disabled(deck.busy)

        }
      }.padding(20)
    }
  }
}
