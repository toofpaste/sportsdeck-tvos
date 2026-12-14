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
private func channelTitle(_ c: Channel, _ hidden: Bool) -> String {
  if c.community { return c.communityTitle(hidden) }
  return hidden && ["web", "recording", "addon"].contains(c.kind)
    ? "\(c.group) \(c.id.prefix(4))" : c.name
}
// Keep the text legible in all three remote states, independent of the system button tint.
private struct SpotlightAction: View {
  let title: String
  let icon: String
  var primary = false
  let action: () -> Void
  @FocusState private var focused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: icon)
        .labelStyle(.titleAndIcon)
        .font(.system(size: 30, weight: .bold))
        .lineLimit(1)
        .foregroundStyle(focused || primary ? Color.ink : Color.white)
        .padding(.horizontal, 36)
        .frame(minWidth: primary ? 386 : 220, minHeight: 74)
        .background(focused ? Color.white : primary ? .sea : .ink.opacity(0.86), in: Capsule())
        .overlay(
          Capsule().stroke(focused ? Color.ink : .white.opacity(0.38), lineWidth: focused ? 4 : 2)
        )
        .overlay(Capsule().inset(by: -6).stroke(focused ? Color.white : .clear, lineWidth: 4))
        .scaleEffect(focused && !reduceMotion ? 1.045 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: focused)
    }
    .buttonStyle(.plain)
    .focused($focused)
    .accessibilityLabel(title)
  }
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
  @State var highlighted: String?
  @State var station: Channel?
  @State var detail: Event?
  @Namespace var region
  var body: some View {
    let events = deck.liveGames(deck.listings)
    let next = deck.listings.first {
      $0.board != nil && $0.end > deck.now && $0.status != "postponed"
    }
    let game =
      events.first { $0.id == highlighted } ?? (station == nil ? events.first : nil)
      ?? (deck.data.channels.isEmpty ? next : nil)
    let c = station ?? (game == nil ? deck.data.channels.first : nil)
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 10) {
        if game == nil && deck.data.channels.isEmpty && !deck.busy {
          Heading(title: "Matchday")
          Welcome()
        } else {
          spotlight(game, c)
          EventRail(title: "Live Now", events: events) { e in
            highlighted = e.id
            station = nil
          }
          if !deck.testing {
            RedZoneButton(home: true).padding(.horizontal, 40).padding(.vertical, 15)
          }
          ChannelRail(title: "Recently checked HLS feeds", channels: deck.checkedChannels)
          ChannelRail(
            title: "Sports channels",
            channels: deck.data.channels.filter {
              !$0.community && $0.group != Discovery.Directory.us.label
            }
          ) {
            ch in
            highlighted = nil
            station = ch
          }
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
          ChannelRail(
            title: "Recently Used Sources",
            channels: deck.profile.recent.compactMap { id in
              deck.data.channels.first { $0.id == id }
            })
        }
      }.padding(.bottom, 40)
    }.focusScope(region).background(Color.ink.ignoresSafeArea())
      .sheet(item: $detail) { e in EventDetail(event: e) }
      .onChange(of: deck.now) { _, now in
        if let highlighted, !events.contains(where: { $0.id == highlighted }) {
          self.highlighted = nil
        }
        if let channel = station, !deck.data.channels.contains(where: { $0.id == channel.id }) {
          station = nil
        }
      }
  }
  func spotlight(_ game: Event?, _ channel: Channel?) -> some View {
    let title =
      game?.label(deck.profile.spoilers) ?? channel.map { channelTitle($0, deck.profile.spoilers) }
      ?? "Finding sports channels…"
    let web = game.flatMap { deck.webFeed($0) }
    let native = game.map { !deck.candidates($0).isEmpty } ?? false
    let unavailable = game != nil && !native
    return VStack(alignment: .leading, spacing: 14) {
      Heading(
        title: deck.adding
          ? "Choose a game to add"
          : web != nil
            ? "StreamEast" : deck.discoveryState.isEmpty ? "Matchday" : deck.discoveryState)
      Spacer(minLength: 8)
      HStack(spacing: 16) {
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
      }.font(.caption.bold()).tracking(1.5).padding(.leading, 40)
      Text(title).font(.system(size: 72, weight: .heavy, design: .rounded)).lineLimit(2)
        .minimumScaleFactor(0.65)
        .frame(width: 1480, alignment: .leading).padding(.leading, 40)
      HStack(spacing: 36) {
        if game != nil || channel != nil {
          if let game, deck.prefersPremium(game) {
            PremiumButton(game: game, primary: true).prefersDefaultFocus(true, in: region)
          } else if let web, let game, !deck.adding {
            WebFeedButton(
              match: web,
              native: native
                ? {
                  deck.play(deck.latest(game))
                } : nil
            ).prefersDefaultFocus(true, in: region)
          } else {
            SpotlightAction(
              title: unavailable
                ? "Where to watch"
                : deck.adding
                  ? "Add to multiview" : game != nil ? "Watch best feed" : "Watch channel",
              icon: unavailable ? "tv" : deck.adding ? "plus" : "play.fill", primary: true
            ) {
              if let game {
                if unavailable { detail = game } else { deck.play(game) }
              } else if let channel {
                deck.watch(channel: channel)
              }
            }
            .accessibilityIdentifier("primary-watch").prefersDefaultFocus(true, in: region)
          }
          if let game, deck.prefersPremium(game) {
            SpotlightAction(title: "Details & feeds", icon: "list.bullet") { detail = game }
            if let web { WebFeedButton(match: web) }
          } else if let web, let game, !deck.adding {
            SpotlightAction(title: "Details & feeds", icon: "list.bullet") { detail = game }
            if native {
              SpotlightAction(title: "Multiview", icon: "square.grid.2x2.fill") {
                deck.play(game, add: true)
              }
            } else {
              PremiumButton(game: web.event)
            }
          } else if unavailable {
            Text(game?.current(deck.now) == true ? "No matched feed" : "Check broadcaster details")
              .font(.headline).foregroundStyle(.white)
          } else if let game {
            SpotlightAction(title: "Details & feeds", icon: "list.bullet") { detail = game }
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
      }.padding(.horizontal, 40).padding(.vertical, 24)
    }.padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 405, alignment: .leading)
      .background {
        Image(uiImage: UIImage(named: "Night.png") ?? UIImage()).resizable().scaledToFill().frame(
          maxWidth: .infinity, maxHeight: 490
        ).clipped().accessibilityHidden(true)
      }
  }
}
struct EventRail: View {
  let title: String, events: [Event]
  var highlight: ((Event) -> Void)? = nil
  var body: some View {
    if !events.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          Text(title).font(.title3.bold())
          Spacer()
          Label("Select to watch or see details", systemImage: "circle.circle")
            .foregroundStyle(.secondary).font(
              .caption)
        }.padding(.horizontal, 40)
        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 26) {
            ForEach(events.prefix(100)) { event in EventCard(event: event, highlight: highlight) }
          }.padding(.horizontal, 40).padding(.vertical, 27)
        }.focusSection()
      }
    }
  }
}
struct EventCard: View {
  @EnvironmentObject var deck: Deck
  let event: Event
  var highlight: ((Event) -> Void)?
  @State var detail = false
  @State private var premium = false
  @FocusState var focused: Bool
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
        detail = true
      }
    } label: {
      BroadcastFace(
        title: label, kicker: event.league,
        badge: event.coverage == .demo ? "DEMO" : event.liveBadge(deck.now),
        icon: symbol(event.section), focused: focused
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
    }.buttonStyle(.plain).focused($focused)
      .onChange(of: focused) { _, value in if value { highlight?(event) } }
      .accessibilityLabel(
        "\(event.league), \(label), \(event.coverage.rawValue), \(count) native sources, \(web?.total ?? 0) web servers"
      )
      .onPlayPauseCommand {
        if deck.prefersPremium(event) {
          premium = true
        } else if (web == nil || deck.adding) && live && count > 0 {
          deck.play(event)
        } else {
          detail = true
        }
      }
      .contextMenu {
        Button("Details & feeds") { detail = true }
        if live && count > 0 { Button("Add to multiview") { deck.play(event, add: true) } }
        Button("Remind me") { deck.profile.reminders.insert(event.id) }
      }
      .sheet(isPresented: $detail) { EventDetail(event: event) }
      .modifier(PremiumPresentation(presented: $premium, game: event))
  }
}
struct BroadcastFace<Footer: View>: View {
  let title: String, kicker: String, badge: String, icon: String, focused: Bool
  @ViewBuilder var footer: () -> Footer
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    let colors: [Color] = [.teal, .blue, .indigo, .orange, .purple]
    let color = colors[Int((UInt64(key(kicker + title), radix: 16) ?? 0) % 5)]
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(kicker.uppercased()).lineLimit(1).foregroundStyle(Color.sea)
        Spacer()
        Text(badge).foregroundStyle(Color.ember)
      }.font(.system(size: 22, weight: .bold))
      Text(title).font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
        .lineLimit(2).minimumScaleFactor(0.76)
      Spacer(minLength: 0)
      HStack { footer() }.font(.system(size: 23, weight: .medium)).foregroundStyle(
        .white.opacity(0.84))
    }.padding(25).frame(width: 420, height: 220, alignment: .leading)
      .background(alignment: .bottomTrailing) {
        Image(systemName: icon).font(.system(size: 182, weight: .black)).foregroundStyle(
          .white.opacity(0.09)
        ).rotationEffect(.degrees(-18)).offset(x: 33, y: 20).accessibilityHidden(true)
      }
      .background(
        LinearGradient(
          colors: [color.opacity(focused ? 0.64 : 0.36), .ink], startPoint: .topTrailing,
          endPoint: .bottomLeading)
      )
      .clipShape(RoundedRectangle(cornerRadius: 23))
      .overlay(
        RoundedRectangle(cornerRadius: 23).stroke(
          focused ? .white : Color.white.opacity(0.16), lineWidth: focused ? 6 : 1)
      )
      .scaleEffect(focused && !reduced ? 1.045 : 1)
      .animation(reduced ? nil : .easeOut(duration: 0.16), value: focused)
  }
}
struct ChannelRail: View {
  @EnvironmentObject var deck: Deck
  let title: String, channels: [Channel]
  var highlight: ((Channel) -> Void)? = nil
  @FocusState var selected: String?
  var body: some View {
    if !channels.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        Text(title).font(.title3.bold()).padding(.horizontal, 40)
        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 26) {
            ForEach(channels) { c in
              Button {
                deck.watch(channel: c)
              } label: {
                BroadcastFace(
                  title: channelTitle(c, deck.profile.spoilers), kicker: c.group, badge: c.country,
                  icon: symbol(c.name), focused: selected == c.id
                ) {
                  Label(deck.adding ? "Add to grid" : "Watch", systemImage: "play.fill")
                  Spacer()
                  if deck.profile.favorites.contains(c.name) { Image(systemName: "star.fill") }
                }
              }.buttonStyle(.plain).focused($selected, equals: c.id)
                .onPlayPauseCommand { deck.watch(channel: c) }
                .contextMenu {
                  Button("Add to multiview") {
                    deck.adding = true
                    deck.watch(channel: c)
                  }
                  Button("Toggle favorite") { deck.toggleFavorite(c.name) }
                }
            }
          }.padding(.horizontal, 40).padding(.vertical, 27)
        }.focusSection()
          .onChange(of: selected) { _, id in
            if let c = channels.first(where: { $0.id == id }) { highlight?(c) }
          }
      }
    }
  }
}
