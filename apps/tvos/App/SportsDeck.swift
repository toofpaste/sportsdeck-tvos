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
      MainView().environmentObject(deck).preferredColorScheme(.dark).tint(.sea)
        .task { await deck.maintain() }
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
    }.background(Color.ink.ignoresSafeArea())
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
  func launch(_ c: Channel? = nil, _ add: Bool = false) {
    dismiss()
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(400))
      deck.play(event, source: c, add: add)
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 30) {
        Text(event.league + "  /  " + event.coverage.rawValue.uppercased()).foregroundStyle(
          Color.sea)
        Text(event.label(deck.profile.spoilers)).font(.largeTitle.bold())
        Text(
          Date(timeIntervalSince1970: event.start),
          format: .dateTime.weekday().month().day().hour().minute())
        if !deck.candidates(event).isEmpty {
          HStack {
            Button("Watch Best Source") { launch() }
            Button("Add to multiview") { launch(nil, true) }
          }
        } else {
          Text(event.start > utc ? "Upcoming" : "No playable source available")
          Button("Refresh sources") { Task { await deck.refresh() } }
        }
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
        if deck.data.channels.contains(where: { $0.id == event.channel && $0.managed }),
          let hub = deck.hub
        {
          HStack {
            Button("Before • \(pre) min") { pre = (pre + 2) % 12 }
            Button("After • \(post) min") { post = (post + 5) % 65 }
            Button("Record on server") {
              Task {
                do {
                  try await hub.send(
                    "record", ["event": event.id, "pre": String(pre), "post": String(post)])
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
