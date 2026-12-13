import SwiftUI

struct WebFeedButton: View {
  let match: WebMatch
  var native: (() -> Void)? = nil
  private struct Selection: Identifiable {
    let id = UUID()
    let game: WebMatch
    let native: (() -> Void)?
  }
  @State private var presented: Selection?
  @State private var requestedNative: (() -> Void)?
  var body: some View {
    Button {
      presented = Selection(game: match, native: native)
    } label: {
      Label("Watch StreamEast", systemImage: "play.fill")
    }
    .accessibilityIdentifier("web-watch")
    .fullScreenCover(
      item: $presented,
      onDismiss: {
        let action = requestedNative
        requestedNative = nil
        action?()
      }
    ) { selection in
      MatchPlayer(
        match: selection.game,
        native: selection.native == nil
          ? nil
          : {
            requestedNative = selection.native
            presented = nil
          })
    }
  }
}

// The provider switches between its own servers in Auto. Native source recovery stays
// with the tile coordinator. Neither system treats a loaded web page as video playback.
private struct MatchPlayer: View {
  @EnvironmentObject var deck: Deck
  @Environment(\.dismiss) private var dismiss
  let match: WebMatch
  let native: (() -> Void)?
  @State private var attempt = TVPlayback()
  @State private var capabilities = ""
  @State private var formatFailure = false
  @State private var latest: WebMatch?
  @State private var selected: MatchServer?
  @State private var surface: UIView?
  @State private var message = "Loading player…"
  @State private var selectionMessage = ""
  @State private var choosing = false
  @State private var handoff = false
  @State private var showModes = false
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
      } else if formatFailure {
        recovery
      } else {
        Text(message).multilineTextAlignment(.center).padding()
      }
      VStack {
        if controls {
          HStack {
            Button("Back") { dismiss() }
            Text(match.event.label(deck.profile.spoilers)).lineLimit(1)
              .font(.headline).minimumScaleFactor(0.75).frame(
                maxWidth: .infinity, alignment: .leading)
            #if os(tvOS)
              if !formatFailure {
                Button(action: toggleVideo) { Image(systemName: "playpause.fill") }
                  .accessibilityLabel("Play / Pause")
              }
            #endif
            Button("Servers") { choosing = true }
            Button("Retry") {
              choose(selected)
            }
            #if os(tvOS)
              Button("Player") { showModes = true }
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
      .sheet(isPresented: $showModes) {
        VStack(spacing: 24) {
          Text("Player options").font(.title2.bold())
          Text(TVPlayback.report(capabilities)).font(.caption)
          Text(
            "Mobile requests the iPhone player. Apple TV mode tries built-in HLS playback for compatible feeds."
          )
          .font(.caption).frame(maxWidth: 960).multilineTextAlignment(.center)
          Button("Try " + attempt.mode.alternate.rawValue + " mode") {
            showModes = false
            attempt.switchMode()
            revision = UUID()
          }
          Button("Back") { showModes = false }
        }
      }
      .sheet(isPresented: $handoff) {
        VStack(spacing: 24) {
          Text("Open this game on your phone").font(.title2)
          if let link { QR(address: link.absoluteString) }
          Text("Scan to open the same feed in Safari or choose this game in SportsDeck on iPhone.")
          Text(
            "Use AirPlay or Control Center → Screen Mirroring and select this Apple TV if supported."
          )
          .font(.caption)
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
      surface = nil
      deck.usingWebPlayer = false
      if let previousAudio, deck.tiles.contains(where: { $0.id == previousAudio }) {
        deck.listen(previousAudio)
      }
      UIApplication.shared.isIdleTimerDisabled = deck.showPlayer
    }
    .task(id: revision) { await play() }
  }

  private var recovery: some View {
    HStack(spacing: 76) {
      VStack(alignment: .leading, spacing: 28) {
        Label("This stream won’t play on this TV", systemImage: "tv").font(.title2.bold())
        Text(selected?.label ?? "Automatic server selection").foregroundStyle(Color.sea)
        Text(
          "Try another server or open this feed on iPhone. Some video formats need browser features unavailable on Apple TV."
        )
        Text(TVPlayback.report(capabilities)).font(.caption).foregroundStyle(.secondary)
        if let native {
          Button("Watch matched TV feed") { native() }
        }
        Button("Choose another server") { choosing = true }
      }.frame(width: 850, alignment: .leading)
      if let link {
        VStack(spacing: 24) {
          QR(address: link.absoluteString)
          Text("Scan with iPhone").font(.headline)
          Text("Play in Safari, then use AirPlay or Screen Mirroring if supported.")
            .font(.caption).multilineTextAlignment(.center)
        }.frame(width: 500)
      }
    }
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
    attempt = TVPlayback()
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
  private func handleFormatFailure() {
    if attempt.observe("format") {
      revision = UUID()
    } else {
      if let surface { MatchViewClose(surface) }
      surface = nil
      formatFailure = true
      controls = true
    }
  }

  private func play() async {
    guard !Task.isCancelled else { return }
    if let surface { MatchViewClose(surface) }
    surface = nil
    controls = true
    formatFailure = false
    capabilities = ""
    #if DEBUG
      let hlsTest = ProcessInfo.processInfo.arguments.contains("--tv-hls-probe")
      if deck.testing && hlsTest && attempt.mode == .mobile { attempt.switchMode() }
      if deck.testing && !hlsTest && !ProcessInfo.processInfo.arguments.contains("--tv-web-probe") {
        message = selected?.label ?? "Automatic server selection"
        if ProcessInfo.processInfo.arguments.contains("--format-error") {
          capabilities = attempt.mode == .mobile ? "1100" : "0100"
          handleFormatFailure()
        }
        return
      }
    #endif
    guard let link, current.available(utc) else {
      message = "Listing expired. Open Servers to refresh or return to the schedule."
      return
    }
    #if os(tvOS)
      let created = MatchViewCreate(link, attempt.mode == .mobile)
    #else
      let created = MatchViewCreate(link)
    #endif
    guard let web = created else {
      message = "Web player unsupported on this device. Try the browser handoff or a native feed."
      return
    }
    surface = web
    message = "Loading " + attempt.mode.rawValue + " player…"
    var elapsed = 0
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(1))
      guard !Task.isCancelled else { return }
      elapsed += 1
      let state = MatchViewStatus(web)
      #if os(tvOS)
        let flags = MatchViewCapabilities(web)
        if !flags.isEmpty && flags != capabilities { capabilities = flags }
      #endif
      #if DEBUG && os(tvOS)
        if deck.testing {
          if hlsTest {
            if state == "decoded" || state == "nofixture" || elapsed >= 18 {
              message = "HLS test " + state
              return
            }
          } else if !flags.isEmpty || elapsed >= 12 {
            message = "WebKit probe " + (flags.isEmpty ? state : flags)
            return
          }
          continue
        }
      #endif
      switch state {
      case "format" where !attempt.started:
        handleFormatFailure()
        return
      case "playing":
        message = "Playing"
        if !attempt.started {
          _ = attempt.observe(state)
          controls = false
        }
      case "unavailable", "ended":
        controls = true
        message = state == "ended" ? "Game ended" : "Feed unavailable • Choose another server"
      case "ready" where elapsed < 17, "server" where elapsed < 17:
        message = "Waiting for video • Press play if needed"
      default:
        if !attempt.started && elapsed >= 17 {
          controls = true
          message = "Video not confirmed. Press Play or switch modes in Player."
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
