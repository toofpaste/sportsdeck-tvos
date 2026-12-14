import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI

extension Color {
  static let ink = Color(red: 0.018, green: 0.048, blue: 0.085)
  static let sea = Color(red: 0.37, green: 0.93, blue: 0.77)
  static let ember = Color(red: 1, green: 0.54, blue: 0.39)
}
@main struct SportsDeckApp: App {
  @StateObject var deck = Deck()
  @Environment(\.scenePhase) var scene
  var body: some Scene {
    WindowGroup {
      MainView().environmentObject(deck).preferredColorScheme(.dark)
        .task { await deck.maintain() }
        .task(id: deck.canFetchSchedules ? 1 : deck.autoFind ? 0 : -1) {
          await deck.followMatches()
        }
        .task(id: deck.canFetchSchedules ? 1 : deck.autoFind ? 0 : -1) {
          await deck.followSchedules()
        }
        .onReceive(
          NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
        ) { _ in
          deck.routeGrace = clockNow + 2
        }
        .onReceive(
          NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
        ) { note in
          guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
          deck.interrupted = raw == AVAudioSession.InterruptionType.began.rawValue
          if !deck.interrupted && deck.active {
            for t in deck.tiles where t.playing { t.player.play() }
          }
        }
        .onChange(of: scene) { _, phase in
          deck.active = phase == .active
          for t in deck.tiles {
            if deck.active && t.playing { t.player.play() } else { t.player.pause() }
          }
        }
        .onReceive(
          NotificationCenter.default.publisher(
            for: UIApplication.didReceiveMemoryWarningNotification)
        ) { _ in
          deck.pressure = true
          deck.trim()
        }
    }
  }
}
struct MainView: View {
  @EnvironmentObject var deck: Deck
  @State var selected = 0
  var body: some View {
    TabView(selection: $selected) {
      Home().tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
      Leagues().tabItem { Label("Sports", systemImage: "sportscourt.fill") }.tag(1)
      Guide().tabItem { Label("Guide", systemImage: "rectangle.grid.3x2") }.tag(2)
      Library().tabItem { Label("Library", systemImage: "bookmark.fill") }.tag(3)
      Search().tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(4)
      Settings().tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(5)
    }.id(deck.premiumHome)
      .onChange(of: deck.premiumHome) { _, _ in selected = 0 }
      .background(Color.ink.ignoresSafeArea())
      .overlay(alignment: .bottom) {
        if let text = deck.alarm {
          Button(text) { deck.alarm = nil }
        } else if !deck.notice.isEmpty {
          Text(deck.notice).font(.caption).padding().background(.black.opacity(0.92), in: Capsule())
        }
      }
      .fullScreenCover(isPresented: $deck.showPlayer) { Wall() }
  }
}
struct Heading: View {
  let title: String
  @EnvironmentObject var deck: Deck
  var body: some View {
    HStack {
      Label("SPORTSDECK", systemImage: "rectangle.stack.fill").font(.headline.bold()).tracking(3)
        .foregroundStyle(Color.sea)
      Text(" /  " + title).foregroundStyle(.secondary)
      Spacer()
      if deck.busy { ProgressView() }
      if deck.hub != nil {
        Label(
          deck.linked ? "Paired" : "Reconnecting", systemImage: "antenna.radiowaves.left.and.right"
        ).font(.caption)
      }
      if !deck.tiles.isEmpty {
        Button("Return to player") {
          deck.adding = false
          deck.showPlayer = true
        }
        Button("Stop Playback") { deck.stopAll() }
      }
    }.padding(.horizontal, 40)
  }
}
struct Welcome: View {
  @EnvironmentObject var deck: Deck
  @State var setup = false
  var body: some View {
    VStack(alignment: .leading, spacing: 32) {
      Label("GAME DAY", systemImage: "play.square.stack.fill").foregroundStyle(Color.sea).tracking(
        4)
      Text("Build your live lineup.").font(.system(size: 82, weight: .bold))
      Text("Connect a playlist, pair your phone, or try four synthetic feeds.").foregroundStyle(
        .secondary)
      HStack {
        Button("Add source or pair") { setup = true }
        Button("Find public sports") {
          deck.autoFind = true
          Task { await deck.refresh() }
        }
        Button("Try demo") {
          deck.profile.demo = true
          Task { await deck.refresh() }
        }
      }
      Text("Public channel availability varies. A listing does not confirm event rights.").font(
        .caption)
    }.padding(70).sheet(isPresented: $setup) { Settings() }
  }
}
struct EventDetail: View {
  @EnvironmentObject var deck: Deck
  @Environment(\.dismiss) var dismiss
  let event: Event
  @State var pre = 2
  @State var post = 10
  @State var feedback = ""
  @State private var showSources = false
  @State private var showChannels = false
  @State private var showOptions = false
  func launch(_ c: Channel? = nil, _ add: Bool = false) {
    dismiss()
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(400))
      deck.play(deck.latest(event), source: c, add: add)
    }
  }
  var body: some View {
    let game = deck.latest(event)
    ScrollView {
      VStack(alignment: .leading, spacing: 30) {
        Text(event.league + "  /  " + event.coverage.rawValue.uppercased()).foregroundStyle(
          Color.sea)
        Text(game.label(deck.profile.spoilers)).font(.largeTitle.bold())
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
            if match.available(deck.now) {
              WebFeedButton(
                match: match, native: deck.candidates(game).isEmpty ? nil : { launch() })
            }
            Text("EmbedSE • " + match.serverSummary).font(.caption).foregroundStyle(Color.sea)
          }
          Text(
            "Choose Servers in the player for individual or team feeds. Browser playback may include ads."
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        if !deck.candidates(game).isEmpty {
          HStack {
            Button("Watch Best Source") { launch() }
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
                  dismiss()
                  Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    deck.watch(channel: channel)
                  }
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
            Button("Connect provider") { showSources = true }
          }.sheet(isPresented: $showSources) { Settings() }
        }
        if let board = game.board, let destination = game.viewingPage {
          Button(
            board.watch == nil ? "Official " + game.league + " viewing options" : "Watch on NBA.com"
          ) { showOptions = true }
          .sheet(isPresented: $showOptions) {
            VStack(spacing: 28) {
              Text(game.label(deck.profile.spoilers)).font(.title2.bold())
              QR(address: destination)
              Text("Scan to open " + game.league + ".com on your phone")
              Text(
                "The league page may show scores. Access depends on your subscription and location."
              ).font(.caption)
              Button("Back") { showOptions = false }
            }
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
        Button("Back") { dismiss() }
      }.padding(68)
    }
  }
}
