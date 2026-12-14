import AVFoundation
import SwiftUI
import UIKit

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

enum Page: Hashable {
  case game(Event)
  case redZone, settings
  case community(Event?, Bool)
  case browser(String)
}

@MainActor final class Routes: ObservableObject {
  @Published var path = [Page]()
  func open(_ page: Page) { path.append(page) }
}

private enum Panel: String, CaseIterable {
  case home = "Home"
  case sports = "Sports"
  case guide = "Guide"
  case library = "Library"
  case search = "Search"
  case settings = "Settings"
  var symbol: String {
    switch self {
    case .home: "house.fill"
    case .sports: "sportscourt.fill"
    case .guide: "rectangle.grid.3x2"
    case .library: "bookmark.fill"
    case .search: "magnifyingglass"
    case .settings: "gearshape.fill"
    }
  }
}

struct MainView: View {
  @EnvironmentObject var deck: Deck
  @StateObject private var routes = Routes()
  @State private var selected = Panel.home
  var body: some View {
    NavigationStack(path: $routes.path) {
      VStack(spacing: 0) {
        navigation
        Group {
          switch selected {
          case .home: Home()
          case .sports: Leagues()
          case .guide: Guide()
          case .library: Library()
          case .search: Search()
          case .settings: Settings()
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      }
      .background(Color.ink.ignoresSafeArea())
      .toolbar(.hidden, for: .navigationBar)
      .navigationDestination(for: Page.self) { page in
        destination(page)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .background(Color.ink.ignoresSafeArea())
          .navigationBarTitleDisplayMode(.inline)
          .toolbar(.visible, for: .navigationBar)
          .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
              Button("Done") { routes.path.removeAll() }
            }
          }
      }
    }
    .environmentObject(routes)
    .onChange(of: deck.premiumHome) { _, _ in
      routes.path.removeAll()
      selected = .home
    }
    .buttonStyle(DeckButton())
    .textFieldStyle(.roundedBorder)
    .scrollDismissesKeyboard(.interactively)
    .overlay(alignment: .bottom) {
      if let alarm = deck.alarm {
        Button(alarm) { deck.alarm = nil }.buttonStyle(DeckButton(primary: true))
      } else if !deck.notice.isEmpty {
        Button(deck.notice) { deck.notice = "" }.buttonStyle(DeckButton())
      }
    }
    .onChange(of: deck.showPlayer) { _, presented in
      if presented {
        routes.path.removeAll()
        deck.adding = false
      }
    }
    .fullScreenCover(isPresented: $deck.showPlayer) { Wall().tint(.sea) }
    .statusBarHidden()
  }
  @ViewBuilder private func destination(_ page: Page) -> some View {
    switch page {
    case .game(let event): EventDetail(event: event).navigationTitle("Details & feeds")
    case .redZone: RedZonePicker().navigationTitle("NFL RedZone")
    case .settings: Settings().navigationTitle("Settings")
    case .community(let game, let redZone):
      CommunityPicker(game: game, redZone: redZone).navigationTitle("Community links")
    case .browser(let address): VideoBrowser(address: address).navigationTitle("Video page")
    }
  }

  private var navigation: some View {
    HStack(spacing: 6) {
      HStack(spacing: 0) {
        ForEach(Panel.allCases, id: \.self) { panel in
          Button {
            selected = panel
          } label: {
            HStack(spacing: 5) {
              Image(systemName: panel.symbol)
              Text(panel.rawValue)
            }
            .lineLimit(1).minimumScaleFactor(0.76)
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 34)
            .background(.white.opacity(selected == panel ? 0.14 : 0), in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
          }
          .accessibilityLabel(panel.rawValue)
          .accessibilityAddTraits(selected == panel ? .isSelected : [])
        }
      }
      .buttonStyle(.plain)
      .padding(.horizontal, 4)
      .background(.white.opacity(0.065), in: Capsule())
      .frame(maxWidth: 620)
      if !deck.tiles.isEmpty {
        Button {
          deck.showPlayer = true
        } label: {
          Image(systemName: "play.rectangle.fill").frame(width: 44, height: 44)
        }.accessibilityLabel("Return to player").buttonStyle(.plain).foregroundStyle(Color.sea)
      }
    }.padding(.vertical, 3)
  }
}

struct DeckButton: ButtonStyle {
  var primary = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 14, weight: .semibold))
      .foregroundStyle(primary ? Color.ink : Color.white)
      .padding(.horizontal, 15).frame(minHeight: 42)
      .background(primary ? Color.sea : Color.ink.opacity(0.9), in: Capsule())
      .overlay(Capsule().stroke(.white.opacity(primary ? 0 : 0.27), lineWidth: 1))
      .frame(minHeight: 44)
      .opacity(configuration.isPressed ? 0.62 : 1)
  }
}

struct Heading: View {
  let title: String
  @EnvironmentObject var deck: Deck
  var body: some View {
    HStack(spacing: 10) {
      Label("SPORTSDECK", systemImage: "rectangle.stack.fill").tracking(1.8)
        .foregroundStyle(Color.sea)
      Text("/   " + title).foregroundStyle(.secondary).lineLimit(1)
      Spacer()
      if deck.busy { ProgressView().controlSize(.small) }
      if deck.hub != nil {
        Label(
          deck.linked ? "Paired" : "Reconnecting", systemImage: "antenna.radiowaves.left.and.right")
      }
    }.font(.system(size: 13, weight: .bold))
  }
}

struct Welcome: View {
  @EnvironmentObject var deck: Deck
  @EnvironmentObject var routes: Routes
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Heading(title: "Matchday")
      Text("Build your live lineup.").font(.largeTitle.bold())
      Text("Connect a playlist, pair your computer, or try four synthetic feeds.").foregroundStyle(
        .secondary)
      HStack {
        Button("Add source or pair") { routes.open(.settings) }.buttonStyle(
          DeckButton(primary: true))
        Button("Find public sports") {
          deck.autoFind = true
          Task { await deck.refresh() }
        }
        Button("Try demo") {
          deck.profile.demo = true
          Task { await deck.refresh() }
        }
      }
    }.padding(24)
  }
}
