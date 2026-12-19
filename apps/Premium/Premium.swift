import SwiftUI

struct PremiumButton: View {
  var game: Event? = nil
  var redZone = false
  var settings = false
  var playlist = false
  @EnvironmentObject private var deck: Deck
  var primary = false
  @State private var presented = false
  @AppStorage("se.device") private var linked = false
  var body: some View {
    Button {
      presented = true
    } label: {
      Label(
        playlist
          ? "Premium playlist"
          : settings
            ? (linked ? "Premium games & account" : "Sign in with Google")
            : (primary || deck.premiumReady ? "Watch Premium" : "StreamEast Premium"),
        systemImage: playlist ? "play.tv" : settings ? "person.crop.circle" : "crown.fill")
    }
    .accessibilityIdentifier(
      playlist ? "premium-settings-playlist" : primary ? "premium-watch" : "premium-open"
    )
    .modifier(
      PremiumPresentation(
        presented: $presented, game: game, redZone: redZone,
        settings: settings, playlist: playlist))
  }
}

enum PremiumExit {
  case home
  case channel(Channel)
}

struct PremiumPresentation: ViewModifier {
  @EnvironmentObject private var deck: Deck
  @Binding var presented: Bool
  var game: Event?
  var redZone = false
  var settings = false
  var playlist = false
  @State private var outcome: PremiumExit?

  func body(content: Content) -> some View {
    content.fullScreenCover(
      isPresented: $presented,
      onDismiss: {
        let result = outcome
        outcome = nil
        deck.premiumReady =
          UserDefaults.standard.bool(forKey: "se.device")
          || (!deck.testing && PremiumLink.saved != nil)
        switch result {
        case .home:
          deck.adding = false
          deck.premiumHome = UUID()
        case .channel(let selected):
          #if os(tvOS)
            // A detail sheet may be presenting this cover. Close it before the native player.
            deck.premiumHome = UUID()
            Task { @MainActor in
              try? await Task.sleep(for: .milliseconds(400))
              deck.watch(channel: selected)
            }
          #else
            deck.watch(channel: selected)
          #endif
        case nil: break
        }
      }
    ) {
      PremiumScreen(
        event: game, redZone: redZone,
        playlist: playlist || (!settings && !deck.testing && PremiumLink.saved != nil),
        autoplay: !settings && deck.premiumReady
      ) {
        outcome = $0
        presented = false
      }
    }
  }
}

private struct PremiumSurface: UIViewRepresentable {
  let web: UIView
  func makeUIView(context: Context) -> UIView { web }
  func updateUIView(_ view: UIView, context: Context) {}
}

// The device page itself issues and polls its code. Browser approval never passes
// through SportsDeck, its GitHub Pages player or the optional companion.
private struct PremiumScreen: View {
  typealias Row = StreamEast.Listing
  enum Step { case account, device, home, games, game, feeds, watch, problem, clearing, playlist }
  enum Control { case website, retry, newCode, playlist }
  @FocusState private var focus: Control?
  @State private var failedStep = Step.account
  let event: Event?
  let redZone: Bool
  let autoplay: Bool
  let finish: (PremiumExit) -> Void
  init(
    event: Event?, redZone: Bool, playlist: Bool, autoplay: Bool,
    finish: @escaping (PremiumExit) -> Void
  ) {
    self.event = event
    self.redZone = redZone
    self.autoplay = autoplay
    self.finish = finish
    _step = State(initialValue: playlist ? .playlist : .account)
  }
  @EnvironmentObject private var deck: Deck
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scene
  // This hint only changes the launch button. Recheck the website on every visit.
  @AppStorage("se.device") private var linked = false
  @AppStorage("se.mirror") private var mirror = StreamEast.preferred
  @State private var step: Step
  @State private var request = UUID()
  @State private var web: UIView?
  @State private var checked = false
  @State private var signingIn = false
  @State private var tried = Set<String>()
  @State private var fallback: String?
  @State private var code = ""
  @State private var expires = ""
  @State private var message = ""
  @State private var games: [Row] = []
  @State private var usingPublicSchedule = false
  @State private var game: Row?
  @State private var feeds: [Row] = []
  @State private var feed: Row?
  @State private var choosingMirror = false
  @State private var confirmClear = false
  @State private var controls = true
  @State private var playerReady = false
  @State private var fillPicture = false
  #if DEBUG && os(iOS) && targetEnvironment(simulator)
    @State private var pausedHandoff = false
    @State private var sawFullscreen = false
  #endif
  #if os(iOS)
    @State private var automaticPicture = false
    @State private var requestingPicture = false
    @State private var systemPlayer = false
    @State private var pictureNotice: String?
    @State private var offerPlaylist = false
  #endif
  @State private var mute = false
  @State private var actualMute: Bool?
  @State private var previousAudio: UUID?
  @State private var openMatch = true
  @State private var autoStart = false
  private var host: String { StreamEast.home(fallback ?? mirror).host ?? StreamEast.preferred }
  #if os(tvOS)
    private let spacing: CGFloat = 30
  #else
    private let spacing: CGFloat = 12
  #endif

  var body: some View {
    ZStack {
      (step == .watch ? Color.black : Color.ink).ignoresSafeArea()
      if let web {
        PremiumSurface(web: web).id(ObjectIdentifier(web))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
          .opacity(step == .watch && playerReady ? 1 : 0.001)
      }
      if step == .watch {
        player
      } else {
        VStack(spacing: spacing) {
          header
            #if os(tvOS)
              .focusSection()
            #endif
          switch step {
          case .playlist:
            PremiumPlaylistView(
              teams: game?.teams ?? event?.participants ?? [],
              zone: game.map { $0.league == "NFL" && RedZone.named($0.name) }
                ?? (redZone || event?.coverage == .whiparound), finish: finish)
          case .device: signIn
          case .games: schedule
          case .feeds: servers
          case .problem: recovery
          default:
            Spacer()
            ProgressView()
            Text(
              step == .clearing
                ? "Signing out…"
                : step == .account
                  ? "Checking StreamEast…"
                  : step == .game ? "Finding Premium feeds…" : "Loading games on " + host + "…")
            Spacer()
          }
        }.padding(.horizontal, spacing).padding(.vertical, spacing / 2)
      }
    }
    .onChange(of: controls) { _, visible in
      if step == .watch && !visible { send("fullscreen") }
    }
    #if os(tvOS)
      .onExitCommand { back() }
      .onPlayPauseCommand { if step == .watch { send("toggle") } }
    #else
      .buttonStyle(.bordered).tint(.sea).statusBarHidden()
      .persistentSystemOverlays(step == .watch && !controls ? .hidden : .automatic)
      // iOS owns automatic PiP from system fullscreen. Only the inline Fit/Fill
      // view needs a separate handoff when the app is about to leave the screen.
      .onReceive(
        NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)
      ) { _ in
        guard step == .watch, playerReady, !controls, !automaticPicture, !requestingPicture,
          !systemPlayer
        else {
          return
        }
        automaticPicture = true
        send("pip")
      }
      .onChange(of: scene) { _, phase in
        guard phase == .active, automaticPicture else { return }
        automaticPicture = false
        if step == .watch { send("restore") }
      }
      .alert(
        "Picture in Picture",
        isPresented: Binding(
          get: { pictureNotice != nil }, set: { if !$0 { pictureNotice = nil } }
        )
      ) {
        if offerPlaylist {
          Button("Use Premium playlist") { begin(.playlist) }
        }
        Button("OK", role: .cancel) {}
      } message: {
        Text(pictureNotice ?? "")
      }
    #endif
    .sheet(isPresented: $choosingMirror) { mirrors }
    .alert("Sign out on this device?", isPresented: $confirmClear) {
      Button("Sign out", role: .destructive) { clear() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        "Removes the website session and saved Premium playlist from this device. Your Google account stays signed in on the web."
      )
    }
    .onAppear {
      if step == .watch && playerReady { return }
      deck.usingWebPlayer = true
      previousAudio = deck.focusAudio
      deck.listen(nil)
      UIApplication.shared.isIdleTimerDisabled = true
    }
    .onDisappear {
      #if os(iOS)
        // Presenting the system video controller can cover this SwiftUI view.
        // Keep the authenticated page mounted until the user leaves the feed.
        if step == .watch && (requestingPicture || systemPlayer) { return }
      #endif
      closePage()
      deck.usingWebPlayer = false
      if let previousAudio, deck.tiles.contains(where: { $0.id == previousAudio }) {
        deck.listen(previousAudio)
      }
      UIApplication.shared.isIdleTimerDisabled = deck.showPlayer
    }
    .task(id: request) { await load() }
  }

  private var header: some View {
    HStack(spacing: spacing) {
      Button {
        back()
      } label: {
        Image(systemName: step == .feeds || step == .game ? "chevron.backward" : "xmark")
      }.accessibilityLabel("Close Premium").disabled(step == .clearing)
      Label("StreamEast Premium", systemImage: "crown.fill").font(.headline)
        .foregroundStyle(Color.sea).lineLimit(1).minimumScaleFactor(0.8)
      Spacer()
      if step == .playlist {
        Button("Use website") { reconnect() }
      } else if [.games, .feeds, .device].contains(step) {
        Button("Premium playlist") { begin(.playlist) }
          .accessibilityIdentifier("premium-playlist")
      }
      if step != .device && step != .clearing && step != .playlist {
        Button {
          choosingMirror = true
        } label: {
          Label(host, systemImage: "globe").lineLimit(1).minimumScaleFactor(0.7)
        }.accessibilityLabel("Switch website")
          .accessibilityIdentifier("premium-website")
          .focused($focus, equals: .website)
        if linked || checked {
          Button("Sign out") { confirmClear = true }.accessibilityIdentifier("premium-signout")
        }
      }
    }.font(.caption)
  }

  private var recovery: some View {
    VStack(spacing: spacing) {
      Text(message).multilineTextAlignment(.center).font(.headline)
      HStack(spacing: spacing) {
        Button("Try again") { retry() }
          .accessibilityIdentifier("premium-retry")
          .focused($focus, equals: .retry)
        Button("New sign-in code") { begin(.device) }
          .accessibilityIdentifier("premium-new-code")
          .focused($focus, equals: .newCode)
      }
      .frame(maxWidth: .infinity)
      #if os(tvOS)
        .focusSection()
        .onMoveCommand { direction in
          switch direction {
          case .up: focus = .website
          case .down: focus = .playlist
          case .left: focus = .retry
          case .right: focus = .newCode
          default: break
          }
        }
      #endif
      Button("Use Premium playlist") { begin(.playlist) }
        .accessibilityIdentifier("premium-playlist")
        .focused($focus, equals: .playlist)
        #if os(tvOS)
          .onMoveCommand { if $0 == .up { focus = .retry } }
        #endif
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    #if os(tvOS)
      .task {
        // Wait until the progress view has been replaced in the focus hierarchy.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled, step == .problem else { return }
        focus = .retry
      }
    #endif
  }

  private var mirrors: some View {
    VStack {
      HStack {
        Text("StreamEast websites").font(.headline)
        Spacer()
        Button("Done") { choosingMirror = false }
      }.padding()
      List {
        ForEach(StreamEast.mirrors, id: \.self) { name in
          ForEach(["v2." + name, name], id: \.self) { site in
            Button {
              mirror = site
              choosingMirror = false
              openMatch = true
              reconnect()
            } label: {
              HStack {
                Text(site)
                Spacer()
                if host == site { Image(systemName: "checkmark") }
              }
            }.accessibilityIdentifier("site-" + site)
          }
        }
      }
    }
  }

  private var signIn: some View {
    HStack(spacing: spacing * 2) {
      #if os(tvOS)
        QR(address: StreamEast.activate.absoluteString).padding(10).background(.white)
      #endif
      VStack(alignment: .leading, spacing: spacing) {
        Text("Sign in with Google").font(.title2.bold())
        #if os(tvOS)
          Text("Scan with your phone or go to auth.streamea.st/activate.")
          Text("Choose Continue with Google and enter this code under QR Sign In.")
        #else
          Text(
            "Open StreamEast in your browser, choose Continue with Google and enter this code under QR Sign In. Return here to finish."
          )
          .font(.subheadline).fixedSize(horizontal: false, vertical: true)
        #endif
        if !code.isEmpty && scene == .active {
          HStack(spacing: spacing) {
            Text(String(code.prefix(3)) + " " + String(code.suffix(3)))
              .font(.system(.largeTitle, design: .monospaced).bold())
              .tracking(3).foregroundStyle(Color.sea).privacySensitive()
              .accessibilityIdentifier("premium-code")
            Text(expires).monospacedDigit().font(.caption)
          }
        } else {
          Text(signingIn ? "Finishing sign-in…" : "Requesting code…").font(.headline)
        }
        HStack(spacing: spacing) {
          #if os(iOS)
            Link("Open StreamEast", destination: StreamEast.activate)
              .buttonStyle(.borderedProminent).tint(.sea).foregroundStyle(Color.ink)
              .disabled(code.isEmpty)
          #endif
          Button("New code") { begin(.device) }.disabled(code.isEmpty)
        }
        Text("Requires Premium. Only approve codes shown on your own device.")
          .font(.caption).foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var schedule: some View {
    VStack(alignment: .leading, spacing: spacing) {
      HStack {
        Text("Live games").font(.title2.bold())
        Spacer()
        Label("Account connected", systemImage: "checkmark.circle.fill").font(.caption)
          .foregroundStyle(
            Color.sea)
        Button("Refresh") { begin(.home) }
      }
      if !message.isEmpty { Text(message).font(.caption) }
      if usingPublicSchedule && !games.isEmpty {
        Text("StreamEast checks Premium access when you choose a game.")
          .font(.caption).foregroundStyle(.secondary)
      }
      if games.isEmpty {
        Text("No live games listed on this site. Try Refresh or switch websites.").foregroundStyle(
          .secondary)
        Spacer()
      } else {
        List(games) { row in
          Button {
            select(row)
          } label: {
            HStack(spacing: spacing) {
              Text(row.league).bold().foregroundStyle(Color.sea)
              Text(row.name).lineLimit(2)
              Spacer()
              Image(systemName: "chevron.right")
            }
          }.accessibilityIdentifier("premium-game")
        }
      }
    }
  }

  private var servers: some View {
    VStack(alignment: .leading, spacing: spacing) {
      Text(game?.name ?? "Choose a game").font(.title2.bold()).lineLimit(1)
      if feeds.isEmpty {
        Text(
          "No Premium feeds listed for this game. Check another game or try the regular StreamEast player."
        )
        Button("Live games") { back() }
        Spacer()
      } else {
        Text("Choose a Premium feed").foregroundStyle(Color.sea)
        List(feeds) { row in
          Button {
            feed = row
            begin(.watch)
          } label: {
            Label(row.name, systemImage: "play.fill")
          }
          .accessibilityLabel(row.name)
          .accessibilityIdentifier("premium-feed")
        }
      }
    }
  }

  private struct SurfaceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
  }
  @ViewBuilder private var player: some View {
    if controls {
      VStack {
        Spacer()
        VStack(alignment: .leading, spacing: spacing) {
          HStack {
            Text(feed?.name ?? "Premium").font(.headline).lineLimit(1)
            Spacer()
            Text(message).font(.caption).lineLimit(2)
            #if os(iOS)
              Button {
                Task { await startPicture() }
              } label: {
                Image(systemName: "pip.enter").frame(minWidth: 32, minHeight: 30)
              }
              .accessibilityLabel("Picture in Picture")
              #if DEBUG && targetEnvironment(simulator)
                .accessibilityValue(sawFullscreen ? "System fullscreen" : "")
              #endif
              .disabled(!playerReady || requestingPicture)
            #endif
          }
          HStack(spacing: spacing) {
            Button("Feeds") { back() }
            Button {
              send("toggle")
            } label: {
              Image(systemName: "playpause.fill")
            }.accessibilityLabel("Play or pause")
            Button((actualMute ?? mute) ? "Unmute" : "Mute") {
              mute = !(actualMute ?? mute)
              send(mute ? "mute" : "unmute")
            }
            Button("Fullscreen") { fullscreen() }
            #if os(iOS)
              Button(fillPicture ? "Fit" : "Fill") {
                fillPicture.toggle()
                controls = false
              }
              .accessibilityHint(
                "Switch between the entire picture and a cropped edge-to-edge view.")
            #endif
            Button("Retry") { begin(.watch) }
          }.frame(maxWidth: .infinity)
        }.padding(spacing).background(
          .black.opacity(0.86), in: RoundedRectangle(cornerRadius: spacing))
      }
    } else {
      Button {
        controls = true
      } label: {
        Color.clear.contentShape(Rectangle())
      }
      .buttonStyle(SurfaceStyle()).ignoresSafeArea().accessibilityLabel("Show controls")
      #if DEBUG && os(iOS) && targetEnvironment(simulator)
        .accessibilityValue(pausedHandoff ? "Paused on handoff" : "")
      #endif
      #if os(tvOS)
        .onMoveCommand { _ in controls = true }
      #endif
    }
  }

  private func fullscreen() {
    controls = false
    #if os(iOS)
      Task { await startPicture(fullscreen: true) }
    #endif
  }

  #if os(iOS)
    // A successful JavaScript call only acknowledges a request. Wait for a
    // presentation change on the same video before giving iOS control.
    private func present(_ page: UIView, _ command: String) async -> String? {
      var result = await read(page, command)?.state
      if result == "requested" {
        for _ in 0..<10 {
          do { try await Task.sleep(for: .milliseconds(200)) } catch { return nil }
          guard web === page, step == .watch, scene == .active else { return nil }
          result = await read(page, "pipStatus")?.state
          if result == "pip" || result == "system" { break }
        }
      }
      guard web === page, step == .watch else { return nil }
      #if DEBUG && targetEnvironment(simulator)
        if result == "system" { sawFullscreen = true }
      #endif
      if result == "system" || result == "pip" { systemPlayer = true }
      return result
    }

    private func startPicture(fullscreen: Bool = false) async {
      guard step == .watch, let page = web, !requestingPicture, scene == .active else { return }
      requestingPicture = true
      defer { if web === page { requestingPicture = false } }
      offerPlaylist = false
      if !fullscreen {
        switch await present(page, "pip") {
        case "pip", "system": return
        case "paused":
          pictureNotice = "Play the video before starting Picture in Picture."
          return
        default: break
        }
      }
      guard web === page, step == .watch, scene == .active, !systemPlayer else { return }
      // If a website PiP request was declined or silently ignored, iOS can
      // still present its own fullscreen controls for the same playing video.
      let result = await present(page, "iosFullscreen")
      guard web === page, step == .watch, scene == .active, !systemPlayer, !fullscreen else {
        return
      }
      if result == "paused" {
        pictureNotice = "Play the video before starting Picture in Picture."
      } else {
        offerPlaylist = true
        pictureNotice =
          "The website didn’t open the iPhone player. You can keep watching here or use your Premium playlist with the native player."
      }
    }
  #endif

  private func closePage() {
    #if os(iOS)
      automaticPicture = false
      requestingPicture = false
      systemPlayer = false
      pictureNotice = nil
    #endif
    if let web { PremiumClose(web) }
    web = nil
    code = ""
    expires = ""
  }
  private func approved() {
    checked = true
    linked = true
    signingIn = false
    if let previous = deck.premiumBrowser { PremiumClose(previous) }
    deck.premiumBrowser = web
    web = nil
    finish(.home)
  }
  private func reconnect() {
    fallback = nil
    signingIn = false
    checked = false
    tried.removeAll()
    begin(.account)
  }
  private func retry() {
    switch failedStep {
    case .home where checked:
      tried.removeAll()
      fallback = nil
      begin(.home)
    case .game, .watch: begin(failedStep)
    case .device: begin(.device)
    case .clearing: confirmClear = true
    default: reconnect()
    }
  }

  private func begin(_ newStep: Step) {
    // Keep the same browser from device approval through game and feed selection.
    // Destroy a playing surface as soon as we leave it so it cannot keep audio.
    code = ""
    expires = ""
    if step == .watch || newStep == .clearing || newStep == .playlist { closePage() }
    if newStep == .device {
      checked = false
      signingIn = false
      tried.removeAll()
      fallback = nil
    }
    step = newStep
    playerReady = false
    message = ""
    controls = true
    actualMute = nil
    request = UUID()
  }
  private func select(_ row: Row) {
    game = row
    feeds = []
    mute = false
    begin(.game)
  }
  private func showGames(_ rows: [Row], publicList: Bool) {
    if signingIn {
      mirror = host
      approved()
      return
    }
    linked = true
    checked = true
    signingIn = false
    mirror = host
    fallback = nil
    tried.removeAll()
    games = rows
    usingPublicSchedule = publicList
    if openMatch {
      openMatch = false
      if let match = StreamEast.singleMatch(games, event: event, zone: redZone, now: utc) {
        autoStart = autoplay
        select(match)
        return
      }
      if event != nil || redZone { message = "No exact live match. Choose a game below." }
    }
    step = .games
  }
  private func back() {
    if step == .problem && failedStep == .watch {
      begin(.feeds)
    } else if step == .problem && failedStep == .game {
      begin(.games)
    } else if step == .watch {
      if controls { begin(.feeds) } else { controls = true }
    } else if step == .feeds || step == .game {
      begin(.games)
    } else if step != .clearing {
      dismiss()
    }
  }
  private func clear() {
    begin(.clearing)
    if let pending = deck.premiumBrowser {
      PremiumClose(pending)
      deck.premiumBrowser = nil
    }
    if !deck.testing {
      do {
        if PremiumLink.saved != nil { try PremiumLink.store(nil) }
      } catch {
        fail("Could not clear your Premium playlist. Try signing out again.")
        return
      }
    }
    PremiumForget { success in
      if success {
        linked = false
        checked = false
        dismiss()
      } else {
        fail("Could not remove this session. Try Sign out again.")
      }
    }
  }
  private func recover(_ reason: String) async {
    switch step {
    case .device where signingIn || !code.isEmpty:
      signingIn = true
      begin(.account)
    case .account:
      // Some TV sessions are permitted to watch but cannot load account settings.
      // Only accept the mirror if it independently reports a signed-in account.
      begin(.home)
    case .home:
      if checked && tried.isEmpty && !deck.testing {
        let attempt = request
        let rows = await StreamEast.publicSchedule(host: host)
        guard !Task.isCancelled, request == attempt, step == .home else { return }
        if !rows.isEmpty {
          showGames(rows, publicList: true)
          return
        }
      }
      tried.insert(host)
      if tried.count < 3,
        let next = ["v2.streameast.ph", "v2.streameast.ga", "v2.streameast.fi"].first(where: {
          !tried.contains($0)
        })
      {
        fallback = next
        begin(.home)
        return
      }
      fail("Live games • " + host + " • " + reason + ". Switch websites or try again.")
    default:
      let location =
        step == .device ? "Device approval" : step == .game ? "Premium feeds" : "Premium player"
      fail(location + " • " + reason + ". Please try again.")
    }
  }
  private func fail(_ reason: String) {
    failedStep = step
    begin(.problem)
    message = reason
  }
  private func send(_ command: String) {
    guard let web else { return }
    PremiumRead(web, command, fillPicture) { json in
      #if DEBUG && os(iOS) && targetEnvironment(simulator)
        if command == "pip", deck.testing,
          let reply = try? JSONDecoder().decode(StreamEast.Page.self, from: Data(json.utf8)),
          reply.state == "paused"
        {
          pausedHandoff = true
        }
      #endif
    }
  }
  private func read(_ view: UIView, _ command: String) async -> StreamEast.Page? {
    let json: String = await withCheckedContinuation { continuation in
      PremiumRead(view, command, fillPicture) { continuation.resume(returning: $0) }
    }
    return try? JSONDecoder().decode(StreamEast.Page.self, from: Data(json.utf8))
  }

  private func load() async {
    guard !Task.isCancelled else { return }
    let url: URL
    let command: String
    switch step {
    case .account:
      url = StreamEast.account
      command = "auth"
    case .device:
      url = StreamEast.device
      command = "auth"
    case .home:
      url = StreamEast.home(host)
      command = "home"
    case .game, .watch:
      guard checked, let game, game.valid() else { return }
      let path: String
      if step == .watch {
        guard let feed, feed.valid(for: game) else { return }
        path = feed.path
      } else {
        path = game.path
      }
      guard let target = URL(string: path, relativeTo: StreamEast.home(host))?.absoluteURL else {
        return
      }
      url = target
      command = step == .watch ? "status" : "game"
    default: return
    }
    let page: UIView
    if step == .account, web == nil, let pending = deck.premiumBrowser {
      web = pending
      deck.premiumBrowser = nil
    }
    // A task restarted by dismissal of iOS fullscreen must not reload the feed.
    let returning = step == .watch && playerReady && web != nil
    if let current = web, returning || PremiumNavigate(current, url, step == .watch, false) {
      page = current
    } else {
      closePage()
      guard let created = PremiumCreate(url, StreamEast.hosts, step == .watch, deck.testing) else {
        fail(
          "The StreamEast browser is unavailable on this device. Use your Premium M3U + HLS playlist in Direct sources."
        )
        return
      }
      page = created
      web = page
    }
    var readErrors = 0
    var ticks = 0
    var started = returning
    var requestedSound = returning
    var triedSignIn = false
    var triedHandoff = false
    while !Task.isCancelled && web === page {
      try? await Task.sleep(for: .milliseconds(750))
      guard !Task.isCancelled, web === page else { return }
      if scene != .active { continue }
      let answer = await read(page, command)
      guard !Task.isCancelled, web === page else { return }
      ticks += 1
      if answer == nil || answer?.state == "reading" {
        readErrors += 1
        if readErrors < 5 { continue }
        await recover("Cannot read page")
        return
      }
      readErrors = 0
      // Let the website complete automatic sign-in first. If its embedded check
      // doesn't see the approved browser session, use its own Sign In link once.
      let guest = answer?.state == "guest" || (answer?.guest == true && !checked)
      let redirected = answer?.state == "failed" && answer?.reason == "game redirected"
      if checked && (step == .game || step == .watch)
        && (guest || redirected || answer?.state == "login")
      {
        if ticks < 4 { continue }
        if !triedHandoff {
          triedHandoff = true
          if PremiumNavigate(page, url, step == .watch, true) {
            ticks = 0
            continue
          }
        }
        if !guest || triedSignIn {
          fail(
            redirected
              ? "StreamEast returned a different page for this game. Try another website or use your Premium playlist."
              : "The game still asks for sign-in. Use your Premium playlist to play directly on iPhone."
          )
          return
        }
      }
      if guest && (step == .home || step == .game || step == .watch) {
        if ticks < 4 { continue }
        if !triedSignIn && (signingIn || checked || linked) {
          triedSignIn = true
          _ = await read(page, "connect")
          ticks = 0
          continue
        }
        if step == .home && !signingIn && !checked {
          linked = false
          begin(.device)
        } else {
          await recover("Website did not confirm sign-in")
        }
        return
      }
      switch answer?.state {
      case "login":
        if step == .account && signingIn {
          if ticks < 4 { continue }
          begin(.home)
        } else if checked || (step == .home && signingIn) {
          await recover("Website requested sign-in")
        } else if step == .device {
          fail("StreamEast requested another sign-in. Try a new code.")
        } else {
          linked = false
          begin(.device)
        }
        return
      case "device" where step == .device:
        if let value = StreamEast.code(answer?.code) {
          code = value
          expires = answer?.countdown ?? ""
          ticks = 0
        } else {
          code = ""
        }
      case "expired":
        fail("This code is unavailable or has expired. Try again for a new code.")
        return
      case "approving":
        code = ""
        signingIn = true
      case "check" where step == .device:
        signingIn = true
        begin(.account)
        return
      case "account" where step == .account || step == .device:
        if signingIn || step == .device {
          approved()
          return
        }
        signingIn = false
        checked = true
        linked = true
        begin(.home)
        return
      case "membership":
        fail(
          "StreamEast reports no Premium access on this website. Check your account or switch websites."
        )
        return
      case "home" where step == .home:
        guard checked || answer?.signedIn == true else {
          await recover("Website did not confirm sign-in")
          return
        }
        showGames(StreamEast.listings(answer?.rows), publicList: answer?.signedIn != true)
        return
      case "game" where step == .game && checked:
        feeds = StreamEast.listings(answer?.rows, for: game)
        let start = autoStart
        autoStart = false
        if start, let first = feeds.first {
          feed = first
          begin(.watch)
          return
        }
        step = .feeds
        return
      case "player" where step == .watch:
        playerReady = true
      #if os(iOS)
        case "system" where step == .watch, "pip" where step == .watch:
          #if DEBUG && targetEnvironment(simulator)
            if answer?.state == "system" { sawFullscreen = true }
          #endif
          systemPlayer = true
          continue
      #endif
      case "video" where step == .watch:
        #if os(iOS)
          if systemPlayer && !requestingPicture {
            systemPlayer = false
            controls = true
          }
        #endif
        playerReady = true
        actualMute = answer?.muted
        if answer?.playing == true {
          message = "Playing"
          if !requestedSound {
            requestedSound = true
            if actualMute != mute {
              send(mute ? "mute" : "unmute")
              continue
            }
          }
          if !started {
            started = true
            if actualMute == false || mute { fullscreen() }
          }
        } else {
          message = "Press Play to start"
        }
        continue
      case "failed":
        await recover(answer?.reason ?? "Page unavailable")
        return
      default: break
      }
      if step == .account && ticks >= 10 {
        await recover("Account page unavailable")
        return
      }
      if step == .watch {
        message =
          ticks < 24
          ? "Opening Premium player…" : "Video not confirmed. Press Play or choose another feed."
        if ticks == 24 { controls = true }
      } else if ticks >= (step == .home ? 16 : 40) {
        await recover("Request timed out")
        return
      }
    }
  }
}
