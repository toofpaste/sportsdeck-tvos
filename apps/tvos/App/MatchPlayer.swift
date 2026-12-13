import SwiftUI

struct WebFeedButton: View {
  let match: WebMatch
  @State private var presented = false
  var body: some View {
    Button {
      presented = true
    } label: {
      Label("Watch StreamEast", systemImage: "play.fill")
    }
    .accessibilityIdentifier("web-watch")
    .fullScreenCover(isPresented: $presented) { MatchPlayer(match: match) }
  }
}

// The provider switches between its own servers in Auto. Native source recovery stays
// with the tile coordinator. Neither system treats a loaded web page as video playback.
private struct MatchPlayer: View {
  @EnvironmentObject var deck: Deck
  @Environment(\.dismiss) private var dismiss
  let match: WebMatch
  @State private var latest: WebMatch?
  @State private var selected: MatchServer?
  @State private var surface: UIView?
  @State private var message = "Loading player…"
  @State private var selectionMessage = ""
  @State private var choosing = false
  @State private var handoff = false
  @State private var revision = UUID()
  @State private var loading = false
  @State private var previousAudio: UUID?
  @State private var controls = true
  private var current: WebMatch { latest ?? match }
  private var link: URL? { current.page(selected) }

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()
      if let surface {
        MatchCanvas(view: surface).id(ObjectIdentifier(surface))
      } else {
        Text(message).multilineTextAlignment(.center).padding()
      }
      VStack {
        if controls {
          HStack {
            Button("Back") { dismiss() }
            Text(match.event.label(deck.profile.spoilers)).lineLimit(1)
              .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            #if os(tvOS)
              Button("Play / Pause") { toggleVideo() }
            #endif
            Button("Servers") { choosing = true }
            Button("Retry") {
              selected = nil
              revision = UUID()
            }
            #if os(tvOS)
              Button("Open on phone") { handoff = true }
            #else
              if let link { Link("Open in browser", destination: link) }
            #endif
          }
          .padding(.horizontal).padding(.vertical, 6).background(.black.opacity(0.76))
        }
        Spacer()
        if controls && surface != nil {
          HStack {
            Text(selected?.name ?? "Automatic").bold().foregroundStyle(Color.sea)
            Text(message).lineLimit(2)
          }
          .font(.caption).padding(10).background(.black.opacity(0.88), in: Capsule())
          .allowsHitTesting(false)
        }
      }
      #if os(iOS)
        if !controls {
          VStack {
            HStack {
              Button {
                controls = true
              } label: {
                Image(systemName: "ellipsis.circle.fill").font(.title).padding(12)
              }.accessibilityLabel("Show controls")
              Spacer()
            }
            Spacer()
          }
        }
      #endif
    }
    #if os(tvOS)
      .onPlayPauseCommand { toggleVideo() }
      .onExitCommand { if controls { dismiss() } else { controls = true } }
      .onMoveCommand { _ in if !controls { controls = true } }
      .sheet(isPresented: $handoff) {
        VStack(spacing: 24) {
          Text("Open this game on your phone").font(.title2)
          if let link { QR(address: link.absoluteString) }
          Text("Scan to try your phone’s browser. AirPlay depends on the player and device.").font(
            .caption)
          Button("Back") { handoff = false }
        }
      }
    #else
      .buttonStyle(.bordered).controlSize(.regular).tint(Color.sea).statusBarHidden()
    #endif
    .sheet(isPresented: $choosing) { serverMenu }
    .onAppear {
      deck.usingWebPlayer = true
      previousAudio = deck.focusAudio
      deck.listen(nil)
      UIApplication.shared.isIdleTimerDisabled = true
    }
    .onDisappear {
      if let surface { MatchViewClose(surface) }
      deck.usingWebPlayer = false
      if let previousAudio, deck.tiles.contains(where: { $0.id == previousAudio }) {
        deck.listen(previousAudio)
      }
      UIApplication.shared.isIdleTimerDisabled = deck.showPlayer
    }
    .task(id: revision) { await play() }
  }

  private var serverMenu: some View {
    List {
      Section(match.event.label(deck.profile.spoilers)) {
        Button("Automatic server selection") { choose(nil) }
        if loading { ProgressView() }
        if !selectionMessage.isEmpty { Text(selectionMessage) }
        ForEach(latest?.servers ?? []) { server in
          Button(server.label) { choose(server) }.disabled(server.state == "offline")
        }
        Button("Back") { choosing = false }
      }
      Section("StreamEast • EmbedSE") {
        Text(
          "Online status comes from the provider. A browser may still reject the player. Try another server or return to game details for other feeds."
        )
      }
    }
    .task { await fetchServers() }
  }

  private func toggleVideo() {
    controls = true
    if let surface { MatchViewToggle(surface) }
  }
  private func choose(_ server: MatchServer?) {
    selected = server
    choosing = false
    revision = UUID()
  }
  private func fetchServers() async {
    loading = true
    selectionMessage = ""
    defer { loading = false }
    #if DEBUG
      if deck.testing {
        latest = match
        return
      }
    #endif
    do {
      let result = try await deck.webAPI.load(match).first
      guard !Task.isCancelled else { return }
      guard let result, result.available(utc) else { throw SourceError.unavailable }
      latest = result
      if result.servers.isEmpty { selectionMessage = "No individual servers listed" }
    } catch {
      latest = nil
      selectionMessage =
        error as? SourceError == .capacity
        ? "Rate limited • Try again in a minute" : "Servers unavailable • Try automatic selection"
    }
  }
  private func play() async {
    if let surface { MatchViewClose(surface) }
    surface = nil
    controls = true
    #if DEBUG
      if deck.testing && !ProcessInfo.processInfo.arguments.contains("--tv-web-probe") {
        message = selected?.label ?? "Automatic server selection"
        return
      }
    #endif
    guard let link, current.available(utc) else {
      message = "Listing expired. Open Servers to refresh or return to the schedule."
      return
    }
    #if os(tvOS)
      let created = MatchViewCreate(link, true)
    #else
      let created = MatchViewCreate(link)
    #endif
    guard let web = created else {
      message = "Web player unsupported on this device. Try the browser handoff or a native feed."
      return
    }
    surface = web
    message = "Loading player…"
    var started = false
    var elapsed = 0
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(1))
      guard !Task.isCancelled else { return }
      elapsed += 1
      let state = MatchViewStatus(web)
      #if DEBUG && os(tvOS)
        if deck.testing {
          let flags = MatchViewCapabilities(web)
          if !flags.isEmpty || elapsed >= 12 {
            message = "WebKit probe " + (flags.isEmpty ? state : flags)
            return
          }
          continue
        }
      #endif
      switch state {
      case "playing":
        message = "Playing"
        if !started {
          started = true
          controls = false
        }
      case "unavailable", "ended":
        controls = true
        message = state == "ended" ? "Game ended" : "Feed unavailable • Choose another server"
      case "ready" where elapsed < 17, "server" where elapsed < 17:
        message = "Waiting for video • Press play if needed"
      default:
        if elapsed >= 17 {
          controls = true
          message = "Video not confirmed. Try Play, Servers or the browser handoff."
        }
      }
    }
  }
}

private struct MatchCanvas: UIViewRepresentable {
  let view: UIView
  func makeUIView(context: Context) -> UIView { view }
  func updateUIView(_ uiView: UIView, context: Context) {}
}
