import AVFoundation
import Foundation
import Network
import SwiftUI

@MainActor final class Deck: ObservableObject {
  @Published var profile: Profile { didSet { save(profile, "profile.v1") } }
  @Published var sources: [Source]
  @Published var hub: Hub?
  @Published var data = Catalog() { didSet { rebuildListings() } }
  @Published private(set) var listings = [Event]()
  @Published private(set) var missingSchedules = Set<String>()
  private(set) var scheduledGames = [Event]()
  @Published private(set) var redZone = [(channel: Channel, program: Event?)]()
  private func updateRedZone() {
    redZone = data.redZoneFeeds(now: utc, blocked: profile.blocked)
  }
  private var nbaCards = [String: (Double, [Event])]()
  private var retryBoard = [String: Double]()
  private var fetchingSchedules = false
  private var lastScheduleDay = ""
  var testing: Bool { ProcessInfo.processInfo.arguments.contains("--demo") }
  var canFetchSchedules: Bool { autoFind && !testing && online && active }
  @Published var tiles = [Tile]()
  @Published var expanded: UUID?
  @Published var showPlayer = false
  @Published var notice = ""
  @Published var busy = false
  @Published var online = true
  @Published var active = true { didSet { if !active { publicCheck?.cancel() } } }
  @Published var pressure = false
  @Published var history = [String]()
  @Published var now = utc
  @Published var linked = false
  @Published var focusAudio: UUID?
  @Published var alarm: String?
  @Published var autoFind = !UserDefaults.standard.bool(forKey: "public.disabled") {
    didSet { UserDefaults.standard.set(!autoFind, forKey: "public.disabled") }
  }
  @Published var adding = false
  @Published var premiumReady =
    !ProcessInfo.processInfo.arguments.contains("--demo")
    && (UserDefaults.standard.bool(forKey: "se.device") || PremiumLink.saved != nil)
  @Published var premiumHome = UUID()
  var premiumBrowser: UIView?
  func prefersPremium(_ game: Event?) -> Bool {
    guard premiumReady, !adding, let game, game.current(now) else { return false }
    return game.coverage == .full || game.coverage == .whiparound
  }
  @Published var discoveryState = ""
  @Published var checkedChannels = [Channel]()
  var publicCheck: Task<Void, Never>?
  private var lastCheck = 0.0
  let automatic = PublicSports()
  let webAPI = MatchService()
  @Published private(set) var webSchedule = WebSchedule()
  @Published private(set) var webStatus = ""
  private var webGames = [WebMatch]()
  private var webRequest = UUID()
  @Published var usingWebPlayer = false { didSet { if usingWebPlayer { publicCheck?.cancel() } } }
  func webMatch(_ game: Event) -> WebMatch? {
    guard autoFind, let match = webSchedule.byEvent[game.id], now - match.event.updated < 300
    else { return nil }
    return match
  }
  func webFeed(_ game: Event) -> WebMatch? {
    guard let match = webMatch(game), match.available(now) else { return nil }
    return match
  }
  var webZone: WebMatch? {
    guard autoFind, let zone = webSchedule.redZone, zone.available(now) else { return nil }
    return zone
  }
  func liveGames(_ rows: [Event]) -> [Event] {
    let live = data.liveListings(rows, at: now, favorite: favorite)
    var games = [Event]()
    var other = [Event]()
    for e in live {
      if webFeed(e) != nil { games.append(e) } else { other.append(e) }
    }
    return games + other
  }
  func followMatches() async {
    if !autoFind {
      webGames = []
      webStatus = ""
      rebuildListings()
    }
    while canFetchSchedules && !Task.isCancelled {
      await updateMatches()
      try? await Task.sleep(for: .seconds(60))
    }
  }
  func updateMatches() async {
    guard canFetchSchedules else { return }
    let token = UUID()
    webRequest = token
    do {
      let games = try await webAPI.load()
      guard token == webRequest, canFetchSchedules, !Task.isCancelled else { return }
      webGames = games
      webStatus = "StreamEast • \(games.filter { $0.available(utc) }.count) live with servers"
    } catch {
      guard token == webRequest, canFetchSchedules, !Task.isCancelled else { return }
      webStatus =
        error as? SourceError == .capacity
        ? "StreamEast is rate limited • Retrying automatically"
        : "StreamEast unavailable • Retrying automatically"
      webGames.removeAll { utc - $0.event.updated >= 300 }
    }
    now = utc
    rebuildListings()
  }
  var health: [String: Health] = [:], circuits = [String: Circuit](), capacity = Capacity()
  var outage = OutageWindow()
  var pendingTile: UUID?
  var interrupted = false
  var routeGrace = 0.0
  var waitingForNetwork: Bool { !online || outage.suspended(at: clockNow) }
  let audio = AudioFocusManager(), network = NWPathMonitor()
  var refreshID = UUID(), revision = -1
  private var notified = Set<String>()
  init() {
    profile =
      UserDefaults.standard.data(forKey: "profile.v1").flatMap {
        try? JSONDecoder().decode(Profile.self, from: $0)
      } ?? Profile()
    sources =
      Vault.get("sources").flatMap { try? JSONDecoder().decode([Source].self, from: $0) } ?? []
    hub = Vault.get("hub").flatMap { try? JSONDecoder().decode(Hub.self, from: $0) }
    health =
      UserDefaults.standard.data(forKey: "health.v1").flatMap {
        try? JSONDecoder().decode([String: Health].self, from: $0)
      } ?? [:]
    if testing { profile.demo = true }
    data = (try? Vault.read()) ?? Catalog()
    if profile.demo && data.channels.isEmpty { data = demoCatalog() }
    if autoFind && !testing, let cached = UserDefaults.standard.data(forKey: "scoreboards.v1") {
      scheduledGames = ((try? JSONDecoder().decode([Event].self, from: cached)) ?? []).filter {
        $0.board != nil && $0.updated > utc - 86400 && $0.end > utc
      }
    }
    #if DEBUG
      if testing && ProcessInfo.processInfo.arguments.contains("--empty-nba-guide") {
        data = Catalog()
        scheduledGames = [
          Event(
            id: "fixture-nba", title: "North Stars at City Waves", league: "NBA",
            start: utc - 600, end: utc + 3600, channel: "",
            participants: ["North Stars", "City Waves"],
            status: "live", sport: "NBA", updated: utc,
            board: GameListing(
              day: "fixture", networks: ["Test Sports"],
              teamNames: [["north stars"], ["city waves"]]))
        ]
      }
    #endif
    #if DEBUG
      if testing && ProcessInfo.processInfo.arguments.contains("--embed-fixture") {
        data = Catalog()
        webGames = [WebMatch.fixture(now: utc)]
      }
    #endif
    rebuildListings()
    network.pathUpdateHandler = { [weak self] path in
      Task { @MainActor in self?.online = path.status == .satisfied }
    }
    network.start(queue: DispatchQueue(label: "SportsDeck.Network"))
    try? AVAudioSession.sharedInstance().setCategory(.playback)
    try? AVAudioSession.sharedInstance().setActive(true)
  }
  func save<T: Encodable>(_ obj: T, _ key: String) {
    if let bytes = try? JSONEncoder().encode(obj), bytes.count < 96000 {
      UserDefaults.standard.set(bytes, forKey: key)
    }
  }
  func log(_ line: String) { history = Array(([line] + history).prefix(36)) }
  func updateSources(_ items: [Source]) async {
    do {
      try Vault.put("sources", JSONEncoder().encode(items))
      sources = items
      await refresh()
    } catch { notice = "Keychain unavailable • pair again or re-enter source" }
  }
  func pair(_ address: String, _ code: String) async {
    guard let base = mediaURL(address) else {
      notice = "Check companion address"
      return
    }
    do {
      var client = Hub(root: base, token: "")
      let reply: [String: String] = try await client.call(
        "pair", ["code": code, "name": "Apple TV"])
      guard let token = reply["token"] else { throw SourceError.invalid }
      client.token = token
      try Vault.put("hub", JSONEncoder().encode(client))
      hub = client
      revision = -1
      await refresh()
    } catch { notice = "Pairing failed • request a new code" }
  }
  private func rebuildListings() {
    let base = data.browse(with: scheduledGames, now: utc)
    webSchedule = WebSchedule(webGames, alongside: base, now: utc)
    listings =
      webGames.isEmpty ? base : (base + webSchedule.additions).sorted { $0.start < $1.start }
    updateRedZone()
  }
  // Separate from provider refresh. Slow playlists, an empty catalog or an unavailable
  // XMLTV server must never block the scoreboard.
  func followSchedules() async {
    if !autoFind && !testing {
      scheduledGames = []
      nbaCards = [:]
      retryBoard = [:]
      missingSchedules = []
      UserDefaults.standard.removeObject(forKey: "scoreboards.v1")
      rebuildListings()
    }
    while canFetchSchedules && !Task.isCancelled {
      await loadSchedules()
      try? await Task.sleep(for: .seconds(30))
    }
  }
  func loadSchedules() async {
    guard canFetchSchedules && !fetchingSchedules else { return }
    fetchingSchedules = true
    defer { fetchingSchedules = false }
    let days = Scoreboard.days(at: utc)
    if lastScheduleDay != days[0] {
      lastScheduleDay = days[0]
      nbaCards = nbaCards.filter { days.contains($0.key) }
      retryBoard = [:]
    }
    for day in days {
      for league in Scoreboard.League.allCases {
        let scope = league.rawValue + day
        guard (retryBoard[scope] ?? 0) <= utc else { continue }
        guard canFetchSchedules && !Task.isCancelled else { return }
        do {
          let primary = try? Scoreboard.parse(
            await fetch(Scoreboard.endpoint(day, league: league), limit: 2_000_000, timeout: 8),
            day: day, now: utc, league: league)
          guard canFetchSchedules && !Task.isCancelled else { return }
          var rows = primary ?? []
          if league == .nba {
            if (nbaCards[day]?.0 ?? 0) <= utc || primary == nil {
              let cards = try? NBAWatch.games(
                await fetch(NBAWatch.page(day), limit: 3_000_000, timeout: 8), day: day, now: utc)
              if let cards { nbaCards[day] = (utc + 300, cards) }
            }
            guard canFetchSchedules && !Task.isCancelled else { return }
            let recent = (nbaCards[day]?.1 ?? []).filter { utc - $0.updated < 600 }
            rows = NBAWatch.combine(rows, recent)
          }
          guard primary != nil || !rows.isEmpty else { throw SourceError.unavailable }
          let now = utc
          scheduledGames = Scoreboard.merge(
            scheduledGames, replacing: day, with: rows, now: now, league: league)
          let near = rows.contains { $0.end > now && $0.start <= now + 1800 }
          retryBoard[scope] = now + (near ? 60 : day == days.first ? 600 : 3600)
          if day == days.first { missingSchedules.remove(league.name) }
          save(scheduledGames, "scoreboards.v1")
          rebuildListings()
        } catch {
          guard !Task.isCancelled && canFetchSchedules else { return }
          retryBoard[scope] = utc + 120
          if day == days.first { missingSchedules.insert(league.name) }
          rebuildListings()
        }
      }
    }
  }
  func latest(_ event: Event) -> Event {
    guard event.board != nil else { return event }
    if let game = scheduledGames.first(where: { $0.id == event.id }) { return game }
    var missing = event
    missing.status = "unavailable"
    return missing
  }
  func recordable(_ event: Event) -> Event? {
    guard !["unavailable", "postponed", "final", "cancelled"].contains(event.status) else {
      return nil
    }
    let managed = Set(data.channels.filter(\.managed).map(\.id))
    guard event.board != nil else { return managed.contains(event.channel) ? event : nil }
    return data.events.first { row in
      managed.contains(row.channel) && row.end > utc && utc - row.updated <= 21600
        && !profile.blocked.contains(event.id + "/" + row.channel)
        && event.scheduleMatch(row, aliases: data.aliases) >= .verifiedMapping
    }
  }
  func refresh() async {
    #if DEBUG
      if testing
        && ProcessInfo.processInfo.arguments.contains(where: {
          ["--empty-nba-guide", "--embed-fixture"].contains($0)
        })
      {
        return
      }
    #endif
    let id = UUID()
    publicCheck?.cancel()
    refreshID = id
    busy = true
    let discover = autoFind && !testing
    var result = profile.demo ? demoCatalog() : Catalog()
    let previous = data
    var errors = 0
    var send: String?
    func append(_ part: Catalog) {
      result.channels += part.channels
      result.events += part.events
      result.aliases.merge(part.aliases) { _, v in v }
    }
    func retain(_ rows: [Channel]) {
      let ids = Set(rows.map(\.id))
      append(Catalog(channels: rows, events: previous.events.filter { ids.contains($0.channel) }))
    }
    if discover {
      discoveryState = "Finding sports channels…"
      do {
        var fresh = try await automatic.refresh()
        guard id == refreshID else { return }
        if fresh.events.isEmpty {
          let ids = Set(fresh.channels.map(\.id))
          fresh.events = previous.events.filter { ids.contains($0.channel) }
        }
        append(fresh)
        if data.channels.isEmpty { data = result }
        discoveryState = "\(fresh.channels.count) public feeds"
      } catch {
        retain(previous.channels.filter { $0.kind == "public" })
        discoveryState = "Discovery unavailable"
      }
    } else {
      discoveryState = ""
    }
    for src in sources where src.enabled {
      do { append(try await src.load()) } catch {
        errors += 1
        retain(previous.channels.filter { $0.account == src.id })
      }
      guard id == refreshID else { return }
    }
    if let hub {
      do {
        let response: SyncData = try await hub.call("catalog")
        guard id == refreshID else { return }
        linked = true
        append(response.catalog)
        if revision != response.revision {
          if !response.favorites.isEmpty { profile.favorites = response.favorites }
          if !response.order.isEmpty {
            profile.order = response.order + sports.filter { !response.order.contains($0) }
          }
          revision = response.revision
        }
        send = response.send
      } catch {
        linked = false
        errors += 1
        retain(previous.channels.filter { $0.kind != "demo" && $0.url.isEmpty })
      }
    } else {
      linked = false
    }
    guard id == refreshID else { return }
    var seen = Set<String>()
    result.channels = result.channels.filter { seen.insert($0.id).inserted }
    seen = []
    result.events = result.events.filter { seen.insert($0.id).inserted }.sorted {
      $0.start < $1.start
    }
    data = result
    now = utc
    busy = false
    notice = errors == 0 ? "" : "\(errors) unavailable • keeping last guide where possible"
    try? Vault.cache(result)
    if !usingWebPlayer, let send, let c = result.channels.first(where: { $0.id == send }) {
      watch(channel: c)
    }
    checkedChannels = checkedChannels.filter { c in discover && result.channels.contains(c) }
    if discover && result.channels.contains(where: { $0.kind == "public" }) {
      if utc - lastCheck > 600, tiles.isEmpty, active, !usingWebPlayer {
        lastCheck = utc
        checkedChannels = []
        let candidates = result.channels
        publicCheck = Task { await checkPublic(candidates, generation: id) }
      }
      Task {
        guard let guide = try? await automatic.guide(), id == refreshID, !guide.isEmpty else {
          return
        }
        let publicIDs = Set(data.channels.filter { $0.kind == "public" }.map(\.id))
        var ids = Set<String>()
        let merged = data.events.filter { !publicIDs.contains($0.channel) } + guide
        data.events = merged.filter { ids.insert($0.id).inserted }.sorted { $0.start < $1.start }
        try? Vault.cache(data)
      }
    }
  }
  func maintain() async {
    await refresh()
    var ticks = 0
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(10))
      if Task.isCancelled { return }
      now = utc
      ticks += 1
      if ticks % 3 == 0 { updateRedZone() }
      save(health, "health.v1")
      pressure =
        ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
      trim()
      for event in listings
      where profile.reminders.contains(event.id) && event.start - now <= 300 && event.end > now
        && notified.insert(event.id).inserted
      {
        alarm = "Starting soon • " + event.label(profile.spoilers)
      }
      if ticks % 90 == 0 {
        await refresh()
      } else if let hub, active, online {
        do {
          let state: [String: String] = try await hub.call("status")
          if state["revision"] != String(revision) || state["send"] != "" || !linked {
            await refresh()
          }
          linked = true
        } catch { linked = false }
      }
    }
  }
  func toggleFavorite(_ name: String) {
    if profile.favorites.contains(name) {
      profile.favorites.removeAll { $0 == name }
    } else {
      profile.favorites.append(name)
    }
  }
  func favorite(_ e: Event) -> Bool {
    profile.favorites.contains(where: {
      e.title.localizedCaseInsensitiveContains($0) || $0 == e.league
    })
  }
  func observe(_ c: Channel, seconds: Double, first: Bool, log: AVPlayerItemAccessLogEvent?) {
    var h = health[c.id] ?? Health()
    h.decay(utc)
    h.played += 1
    if first {
      h.starts += 1
      h.startup = seconds
    }
    if let log, log.indicatedBitrate > 0, log.observedBitrate > 0 {
      h.headroom = log.observedBitrate / log.indicatedBitrate
    }
    if seconds > 120 { circuits[c.id] = nil }
    health[c.id] = h
  }
  func stall(_ c: Channel) { health[c.id, default: Health()].stalled += 1 }
  func failure(_ c: Channel) {
    guard !waitingForNetwork, !pressure else { return }
    circuits[c.id, default: Circuit()].fail(clockNow)
    health[c.id, default: Health()].failures += 1
    log("Source \(key(c.id).prefix(5)) • cooldown")
  }
  func options(_ event: Event) -> [(Channel, Confidence)] {
    if event.id.hasPrefix("channel/") {
      return data.channels.filter {
        $0.id == event.channel && !profile.blocked.contains(event.id + "/" + $0.id)
      }.map { ($0, .explicit) }
    }
    return data.matches(
      latest(event), now: utc, blocked: profile.blocked, approved: profile.approved)
  }
  func candidates(_ event: Event, avoid: Channel? = nil, holding: String = "") -> [Channel] {
    func score(_ c: Channel) -> Double {
      (health[c.id] ?? Health()).score(utc, preferred: profile.preferred.contains(c.id))
        - (avoid?.origin == c.origin ? 0.15 : 0)
    }
    return options(event).filter { c, rank in
      guard rank >= .verifiedMapping, c.id != avoid?.id, (circuits[c.id]?.ready ?? 0) <= clockNow,
        c.kind == "demo" || (!c.url.isEmpty ? mediaURL(c.url) != nil : linked)
      else { return false }
      var budget = capacity
      budget.release(holding)
      return c.account == avoid?.account
        || budget.reserve("test", account: c.account, limit: c.limit, now: clockNow)
    }.map { $0.0 }.sorted { score($0) > score($1) }
  }
  func watch(channel c: Channel) {
    let event =
      data.events.first { $0.channel == c.id && $0.current(utc) }
      ?? Event(
        id: "channel/" + c.id, title: c.community ? c.communityTitle(profile.spoilers) : c.name,
        league: c.group, start: utc, end: utc + 86400,
        channel: c.id,
        coverage: c.kind == "recording" ? .replay : c.kind == "tunarr" ? .personal : .full)
    play(event, source: c, add: adding)
  }
  func play(_ event: Event, source: Channel? = nil, add: Bool = false) {
    if let tile = tiles.first(where: { $0.event.id == event.id }) {
      if let source { tile.retry(source, lock: true) }
      showPlayer = true
      return
    }
    let add = add || adding
    if add && tiles.count >= 4 {
      notice = "Layout full • close a tile first"
      return
    }
    guard let choice = source ?? candidates(event).first else {
      notice = "No playable source available"
      return
    }
    adding = false
    if !add { stopAll() }
    publicCheck?.cancel()
    let tile = Tile(self, event, choice)
    tiles.append(tile)
    if tiles.count == 1 { listen(tile.id) }
    expanded = nil
    tile.start()
    trim()
    showPlayer = true
    profile.recent = Array(([choice.id] + profile.recent.filter { $0 != choice.id }).prefix(16))
  }
  func listen(_ id: UUID?) {
    audio.apply(id, tiles)
    focusAudio = id
    trim()
  }
  func bitrate(for id: UUID) -> Double {
    tiles.count <= 1 || id == audio.selected ? 0 : pressure ? 800000 : 2_500_000
  }
  func trim() {
    for tile in tiles { tile.player.currentItem?.preferredPeakBitRate = bitrate(for: tile.id) }
  }
  func close(_ tile: Tile) {
    tile.stop()
    tiles.removeAll { $0.id == tile.id }
    expanded = nil
    if audio.selected == tile.id { listen(tiles.first?.id) }
    if tiles.isEmpty { showPlayer = false }
    trim()
  }
  func stopAll() {
    adding = false
    tiles.forEach { $0.stop() }
    tiles = []
    listen(nil)
    showPlayer = false
    expanded = nil
  }
  func restore() {
    let list = profile.saved.compactMap { id in listings.first { $0.id == id && $0.current(utc) }
    }
    if list.isEmpty {
      notice = "Saved events are unavailable"
      return
    }
    stopAll()
    for event in list.prefix(4) { play(event, add: true) }
  }
}
