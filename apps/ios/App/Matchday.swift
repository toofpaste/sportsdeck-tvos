import SwiftUI

private func symbol(_ text: String) -> String {
  let names = [
    ("nfl", "football.fill"), ("football", "football.fill"), ("mlb", "baseball.fill"),
    ("nba", "basketball.fill"), ("basketball", "basketball.fill"), ("nhl", "hockey.puck.fill"),
    ("golf", "figure.golf"), ("tennis", "tennisball.fill"), ("soccer", "soccerball"),
    ("racing", "flag.checkered.2.crossed"), ("motorsport", "flag.checkered.2.crossed"),
    ("boxing", "figure.boxing"), ("rugby", "figure.rugby"), ("cricket", "figure.cricket"),
  ]
  return names.first { text.lowercased().contains($0.0) }?.1 ?? "sportscourt.fill"
}
func channelTitle(_ c: Channel, _ hidden: Bool) -> String {
  if c.community { return c.communityTitle(hidden) }
  return hidden && ["web", "recording", "addon"].contains(c.kind)
    ? "\(c.group) \(c.id.prefix(4))" : c.name
}
extension Event {
  func liveBadge(_ now: Double) -> String {
    if current(now) { return board == nil ? "ON NOW" : "LIVE" }
    if status == "live" { return "CHECK STATUS" }
    return status.uppercased()
  }
}
struct Home: View {
  @EnvironmentObject var deck: Deck
  @EnvironmentObject var routes: Routes
  var body: some View {
    let events = deck.liveGames(deck.listings)
    let next = deck.listings.first {
      $0.board != nil && $0.end > deck.now && $0.status != "postponed"
    }
    let game = events.first ?? (deck.data.channels.isEmpty ? next : nil)
    let c = game == nil ? deck.data.channels.first : nil
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 10) {
        if game == nil && deck.data.channels.isEmpty && !deck.busy {
          Welcome()
        } else {
          spotlight(game, c)
          EventRail(title: "Live Now", events: events)
          if !deck.testing { RedZoneButton(home: true).padding(.horizontal, 16) }
          ChannelRail(title: "Recently checked HLS feeds", channels: deck.checkedChannels)
          ChannelRail(
            title: "Sports channels",
            channels: deck.data.channels.filter {
              !$0.community && $0.group != Discovery.Directory.us.label
            }
          )
          ChannelRail(
            title: "US broadcast stations",
            channels: deck.data.channels.filter { $0.group == Discovery.Directory.us.label })
          EventRail(
            title: "Your Teams",
            events: deck.listings.filter { $0.end > deck.now && deck.favorite($0) })
          EventRail(
            title: "Starting Soon",
            events: deck.listings.filter { $0.start > deck.now && $0.start < deck.now + 7200 })
          ChannelRail(
            title: "Continue Watching",
            channels: deck.profile.recent.compactMap { id in
              deck.data.channels.first { $0.id == id }
            })
          EventRail(
            title: "Upcoming Today",
            events: deck.listings.filter {
              $0.start >= deck.now + 7200
                && Calendar.current.isDateInToday(Date(timeIntervalSince1970: $0.start))
            })
          ChannelRail(
            title: "Reliable Sports Channels",
            channels: deck.data.channels.filter { (deck.health[$0.id]?.played ?? 0) > 60 }.sorted {
              (deck.health[$0.id]?.score(utc, preferred: false) ?? 0)
                > (deck.health[$1.id]?.score(utc, preferred: false) ?? 0)
            })
          ChannelRail(
            title: "Recently Recorded / Replays",
            channels: deck.data.channels.filter { ["recording", "web", "addon"].contains($0.kind) })
        }
      }.padding(.bottom, 24)
    }.refreshable { await deck.refresh() }
  }
  func spotlight(_ game: Event?, _ channel: Channel?) -> some View {
    let title =
      game?.label(deck.profile.spoilers) ?? channel.map { channelTitle($0, deck.profile.spoilers) }
      ?? "Finding sports channels…"
    let web = game.flatMap { deck.webFeed($0) }
    let native = game.map { !deck.candidates($0).isEmpty } ?? false
    let unavailable = game != nil && !native
    return VStack(alignment: .leading, spacing: 8) {
      Heading(
        title: deck.adding
          ? "Choose a game to add"
          : web != nil
            ? "StreamEast" : deck.discoveryState.isEmpty ? "Matchday" : deck.discoveryState)
      HStack(spacing: 10) {
        if let game {
          Label(
            game.coverage == .demo ? "SYNTHETIC DEMO" : game.liveBadge(deck.now),
            systemImage: "circle.fill"
          )
          .foregroundStyle(Color.ember)
          Text(game.league.uppercased()).foregroundStyle(Color.sea)
          Text(Date(timeIntervalSince1970: game.start), style: .time)
          if !game.networkLabel.isEmpty {
            Text("•  " + game.networkLabel).foregroundStyle(.white).lineLimit(1)
          }
        } else if let channel {
          Label(channel.group.uppercased(), systemImage: "dot.radiowaves.left.and.right")
            .foregroundStyle(Color.sea)
          Text(channel.country)
        }
      }.font(.caption.bold()).tracking(0.8)
      Text(title).font(.system(size: 32, weight: .heavy, design: .rounded)).lineLimit(2)
        .minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: 10) {
        if game != nil || channel != nil {
          if let game, deck.prefersPremium(game) {
            PremiumButton(game: game, primary: true).buttonStyle(DeckButton(primary: true))
          } else if let web, !deck.adding {
            WebFeedButton(match: web).buttonStyle(DeckButton(primary: true))
          } else {
            SpotlightAction(
              title: unavailable
                ? "Where to watch"
                : deck.adding
                  ? "Add to multiview" : game != nil ? "Watch best feed" : "Watch channel",
              icon: unavailable ? "tv" : deck.adding ? "plus" : "play.fill", primary: true
            ) {
              if let game {
                if unavailable { routes.open(.game(game)) } else { deck.play(game) }
              } else if let channel {
                deck.watch(channel: channel)
              }
            }
            .accessibilityIdentifier("primary-watch")
          }
          if let game, deck.prefersPremium(game) {
            SpotlightAction(title: "Details & feeds", icon: "list.bullet") {
              routes.open(.game(game))
            }
            if let web { WebFeedButton(match: web) }
          } else if let web, let game, !deck.adding {
            SpotlightAction(title: "Details & feeds", icon: "list.bullet") {
              routes.open(.game(game))
            }
            if native {
              SpotlightAction(title: "Multiview", icon: "square.grid.2x2.fill") {
                deck.play(game, add: true)
              }
            } else {
              PremiumButton(game: web.event)
            }
          } else if unavailable {
            Text(game?.current(deck.now) == true ? "No matched feed" : "Check broadcaster details")
              .font(.subheadline).foregroundStyle(.white)
          } else if let game {
            SpotlightAction(title: "Details & feeds", icon: "list.bullet") {
              routes.open(.game(game))
            }
            SpotlightAction(title: "Multiview", icon: "square.grid.2x2.fill") {
              deck.play(game, add: true)
            }
          } else if let channel {
            SpotlightAction(title: "Multiview", icon: "square.grid.2x2.fill") {
              deck.adding = true
              deck.watch(channel: channel)
            }
            let saved = deck.profile.favorites.contains(channel.name)
            SpotlightAction(title: saved ? "Saved" : "Favorite", icon: saved ? "star.fill" : "star")
            {
              deck.toggleFavorite(channel.name)
            }
          }
        } else {
          ProgressView()
        }

      }
    }
    .padding(.horizontal, 16).padding(.vertical, 12)
    .frame(maxWidth: .infinity, minHeight: 152, alignment: .leading)
    .background {
      GeometryReader { proxy in
        Image(uiImage: UIImage(named: "Night.png") ?? UIImage())
          .resizable().scaledToFill()
          .frame(width: proxy.size.width, height: proxy.size.height).clipped()
          .overlay(
            LinearGradient(
              colors: [.ink.opacity(0.08), .ink.opacity(0.3), .ink],
              startPoint: .top, endPoint: .bottom)
          )
          .accessibilityHidden(true)
      }
    }
  }
}

private struct SpotlightAction: View {
  let title: String, icon: String
  var primary = false
  let action: () -> Void
  var body: some View {
    Button(action: action) { Label(title, systemImage: icon).lineLimit(1) }
      .buttonStyle(DeckButton(primary: primary)).accessibilityLabel(title)
  }
}

struct EventRail: View {
  let title: String, events: [Event]
  var body: some View {
    if !events.isEmpty {
      Rail(title: title) {
        ForEach(events) { event in EventCard(event: event) }
      }
    }
  }
}
private struct Rail<Content: View>: View {
  let title: String
  @ViewBuilder var content: () -> Content
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.system(size: 19, weight: .bold)).padding(.horizontal, 16)
      ScrollView(.horizontal, showsIndicators: false) {
        LazyHStack(spacing: 12) { content() }.scrollTargetLayout().padding(.horizontal, 16).padding(
          .vertical, 1)
      }.scrollTargetBehavior(.viewAligned)
    }.padding(.bottom, 4)
  }
}
struct EventCard: View {
  @State private var premium = false
  @EnvironmentObject var deck: Deck
  @EnvironmentObject var routes: Routes
  let event: Event
  var body: some View {
    let live = event.current(deck.now)
    let label = event.label(deck.profile.spoilers)
    let web = deck.webFeed(event)
    let count = live ? deck.candidates(event).count : 0
    Button {
      if deck.prefersPremium(event) {
        premium = true
      } else if (web == nil || deck.adding) && live && count > 0 {
        deck.play(event)
      } else {
        routes.open(.game(event))
      }
    } label: {
      BroadcastFace(
        title: label, kicker: event.league,
        badge: event.coverage == .demo ? "DEMO" : event.liveBadge(deck.now),
        icon: symbol(event.section)
      ) {
        Text(Date(timeIntervalSince1970: event.start), format: .dateTime.weekday().hour().minute())
        Spacer()
        if deck.prefersPremium(event) {
          Label("Premium", systemImage: "crown.fill")
        } else if let web {
          Label("Web • \(web.total)", systemImage: "globe")
        } else if count > 0 {
          Label("\(count)", systemImage: "dot.radiowaves.left.and.right")
        } else {
          Text(event.board?.networks.first ?? (live ? "Details" : "Schedule")).lineLimit(1)
        }
      }
    }.buttonStyle(.plain)
      .accessibilityLabel(
        "\(event.league), \(label), \(event.coverage.rawValue), \(count) native sources, \(web?.total ?? 0) web servers"
      )
      .accessibilityIdentifier("event-" + event.id)
      .modifier(PremiumPresentation(presented: $premium, game: event))
      .contextMenu {
        Button("Details & feeds") { routes.open(.game(event)) }
        if live && count > 0 { Button("Add to multiview") { deck.play(event, add: true) } }
        Button("Remind me") { deck.profile.reminders.insert(event.id) }
      }
  }
}
struct BroadcastFace<Footer: View>: View {
  let title: String, kicker: String, badge: String, icon: String
  @ViewBuilder var footer: () -> Footer
  var body: some View {
    let colors: [Color] = [.teal, .blue, .indigo, .orange, .purple]
    let color = colors[Int((UInt64(key(kicker + title), radix: 16) ?? 0) % 5)]
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text(kicker.uppercased()).lineLimit(1).foregroundStyle(Color.sea)
        Spacer()
        Text(badge).foregroundStyle(Color.ember)
      }.font(.system(size: 11, weight: .bold))
      Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
        .lineLimit(2).minimumScaleFactor(0.76)
      Spacer(minLength: 0)
      HStack { footer() }.font(.system(size: 11, weight: .medium)).foregroundStyle(
        .white.opacity(0.84))
    }.padding(12).frame(width: 202, height: 105, alignment: .leading)
      .background(alignment: .bottomTrailing) {
        Image(systemName: icon).font(.system(size: 92, weight: .black)).foregroundStyle(
          .white.opacity(0.09)
        ).rotationEffect(.degrees(-18)).offset(x: 16, y: 10).accessibilityHidden(true)
      }
      .background(
        LinearGradient(
          colors: [color.opacity(0.36), .ink], startPoint: .topTrailing,
          endPoint: .bottomLeading)
      )
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .overlay(
        RoundedRectangle(cornerRadius: 12).stroke(
          Color.white.opacity(0.16), lineWidth: 1)
      )
  }
}
struct ChannelRail: View {
  @EnvironmentObject var deck: Deck
  let title: String, channels: [Channel]
  var body: some View {
    if !channels.isEmpty {
      Rail(title: title) {
        ForEach(channels) { c in
          Button {
            deck.watch(channel: c)
          } label: {
            BroadcastFace(
              title: channelTitle(c, deck.profile.spoilers), kicker: c.group, badge: c.country,
              icon: symbol(c.name)
            ) {
              Label(deck.adding ? "Add to grid" : "Watch", systemImage: "play.fill")
              Spacer()
              if deck.profile.favorites.contains(c.name) { Image(systemName: "star.fill") }
            }
          }.buttonStyle(.plain)
            .contextMenu {
              Button("Add to multiview") {
                deck.adding = true
                deck.watch(channel: c)
              }
              Button("Toggle favorite") { deck.toggleFavorite(c.name) }
            }
        }
      }
    }
  }
}
