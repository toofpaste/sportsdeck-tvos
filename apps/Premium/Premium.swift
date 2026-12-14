import SwiftUI

struct PremiumButton: View {
  var game: Event? = nil
  var redZone = false
  var settings = false
  @State private var presented = false
  @AppStorage("se.device") private var linked = false
  var body: some View {
    Button {
      presented = true
    } label: {
      Label(
        settings
          ? (linked ? "Premium games & account" : "Sign in with Google") : "StreamEast Premium",
        systemImage: settings ? "person.crop.circle" : "crown.fill")
    }
    .accessibilityIdentifier("premium-open")
    .fullScreenCover(isPresented: $presented) {
      PremiumScreen(event: game, redZone: redZone)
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
  enum Step { case account, device, home, games, game, feeds, watch, problem, clearing }
  enum Control { case website, retry, newCode }
  @FocusState private var focus: Control?
  @State private var failedStep = Step.account
  let event: Event?
  let redZone: Bool
  @EnvironmentObject private var deck: Deck
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scene
  // This hint only changes the launch button. Recheck the website on every visit.
  @AppStorage("se.device") private var linked = false
  @AppStorage("se.mirror") private var mirror = StreamEast.preferred
  @State private var step = Step.account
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
  @State private var mute = false
  @State private var actualMute: Bool?
  @State private var previousAudio: UUID?
  @State private var openMatch = true
  private var host: String { StreamEast.home(fallback ?? mirror).host ?? StreamEast.preferred }
  #if os(tvOS)
    private let spacing: CGFloat = 30
  #else
    private let spacing: CGFloat = 12
  #endif

  var body: some View {
    ZStack {
      Color.ink.ignoresSafeArea()
      if let web {
        PremiumSurface(web: web).id(ObjectIdentifier(web))
          .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
          .opacity(step == .watch ? 1 : 0.001)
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
    #if os(tvOS)
      .onExitCommand { back() }
      .onPlayPauseCommand { if step == .watch { send("toggle") } }
    #else
      .buttonStyle(.bordered).tint(.sea).statusBarHidden()
    #endif
    .sheet(isPresented: $choosingMirror) { mirrors }
    .alert("Sign out on this device?", isPresented: $confirmClear) {
      Button("Sign out", role: .destructive) { clear() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        "Removes the StreamEast session from SportsDeck. Your Google account stays signed in on the web."
      )
    }
    .onAppear {
      deck.usingWebPlayer = true
      previousAudio = deck.focusAudio
      deck.listen(nil)
      UIApplication.shared.isIdleTimerDisabled = true
    }
    .onDisappear {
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
      if step != .device && step != .clearing {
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
          case .left: focus = .retry
          case .right: focus = .newCode
          default: break
          }
        }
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
            Button("Fullscreen") { controls = false }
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
      .buttonStyle(SurfaceStyle()).accessibilityLabel("Show controls")
      #if os(tvOS)
        .onMoveCommand { _ in controls = true }
      #endif
    }
  }

  private func closePage() {
    if let web { PremiumClose(web) }
    web = nil
    code = ""
    expires = ""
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
    // Preserve the first-party browsing context throughout the device handoff.
    // A new view for playback still gets its own media policy in the same profile.
    if [.account, .device, .home].contains(step) && [.account, .device, .home].contains(newStep) {
      code = ""
      expires = ""
    } else {
      closePage()
    }
    if newStep == .device {
      checked = false
      signingIn = false
      tried.removeAll()
      fallback = nil
    }
    step = newStep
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
        select(match)
        return
      }
      if event != nil || redZone { message = "No exact live match. Choose a game below." }
    }
    closePage()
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
    PremiumRead(web, command) { _ in }
  }
  private func read(_ view: UIView, _ command: String) async -> StreamEast.Page? {
    let json: String = await withCheckedContinuation { continuation in
      PremiumRead(view, command) { continuation.resume(returning: $0) }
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
    if let current = web, [.account, .device, .home].contains(step), PremiumNavigate(current, url) {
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
    var started = false
    var requestedSound = false
    var triedSignIn = false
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
        closePage()
        step = .feeds
        return
      case "video" where step == .watch:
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
            if actualMute == false || mute { controls = false }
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
