import AVFoundation
import Network
import SwiftUI
import UIKit

final class Screen: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
  var surface: AVPlayerLayer { layer as! AVPlayerLayer }
}
struct Video: UIViewRepresentable {
  let player: AVPlayer
  func makeUIView(context: Context) -> Screen {
    let v = Screen()
    v.surface.player = player
    return v
  }
  func updateUIView(_ view: Screen, context: Context) { view.surface.player = player }
  static func dismantleUIView(_ view: Screen, coordinator: ()) { view.surface.player = nil }
}
@MainActor final class AudioFocusManager {
  var selected: UUID?
  func apply(_ id: UUID?, _ tiles: [Tile]) {
    for t in tiles { t.player.isMuted = true }
    selected = id
    tiles.first { $0.id == id }?.player.isMuted = false
  }
}
@MainActor final class Tile: ObservableObject, Identifiable {
  let id = UUID(), event: Event, player = AVPlayer()
  unowned var deck: Deck
  @Published var source: Channel
  @Published var recovery = Recovery()
  @Published var message = ""
  private var lastProblem = ""
  @Published var playing = true
  @Published var bitrate: Double?
  @Published var buffer: Double?
  @Published var delay: Double?
  @Published var caption = false
  @Published var language = ""
  private var work: Task<Void, Never>?, watch: Task<Void, Never>?, probe: Task<Void, Never>?
  private var last = 0.0, ignoreUntil = 0.0, opened = 0.0, progressed = false, ended = false,
    closing = false
  private var lease = "", provider: Hub?, looper: Any?, counter = 0
  private var pending: AVPlayer?, pendingLease = "", pendingSlot = "", pendingProvider: Hub?
  private var retryAt = 0.0, offlineRetry = 0.0
  private var priorRelease: Task<Void, Never>?
  init(_ deck: Deck, _ event: Event, _ channel: Channel) {
    self.deck = deck
    self.event = event
    self.source = channel
    player.isMuted = true
    player.actionAtItemEnd = .pause
    recovery.policy = deck.profile.patience
    recovery.begin(channel.id, clockNow)
  }
  func start() {
    prepare(source, reload: true)
    watch = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        guard let self, !Task.isCancelled else { return }
        self.sample()
      }
    }
  }
  func toggle() {
    playing.toggle()
    if playing {
      if player.currentItem == nil && recovery.phase != .exhausted {
        retry(lock: recovery.locked)
      } else {
        player.play()
      }
    } else {
      player.pause()
      cancelPending()
    }
  }
  func seek(_ seconds: Double) {
    ignoreUntil = clockNow + 3
    player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
  }
  func tracks(_ kind: AVMediaCharacteristic) async {
    guard let item = player.currentItem,
      let group = try? await item.asset.loadMediaSelectionGroup(for: kind),
      item === player.currentItem
    else { return }
    var options = group.options.map(Optional.some)
    if kind == .legible { options.append(nil) }
    guard !options.isEmpty else { return }
    let old = item.currentMediaSelection.selectedMediaOption(in: group)
    let next = options[((options.firstIndex(of: old) ?? -1) + 1) % options.count]
    item.select(next, in: group)
    if kind == .legible { caption = next != nil } else { language = next?.displayName ?? "" }
    message = next?.displayName ?? "Captions off"
  }
  func release(_ session: String, _ server: Hub?) {
    if !session.isEmpty, let server {
      let previous = priorRelease
      priorRelease = Task {
        await previous?.value
        try? await server.send("release", ["lease": session])
      }
    }
  }
  func detach() {
    player.pause()
    player.replaceCurrentItem(with: nil)
    if let looper { NotificationCenter.default.removeObserver(looper) }
    looper = nil
    deck.capacity.release(id.uuidString)
    release(lease, provider)
    lease = ""
    provider = nil
  }
  func cancelPending() {
    if deck.pendingTile == id { deck.pendingTile = nil }
    work?.cancel()
    probe?.cancel()
    pending?.pause()
    pending?.replaceCurrentItem(with: nil)
    pending = nil
    deck.capacity.release(pendingSlot)
    pendingSlot = ""
    release(pendingLease, pendingProvider)
    pendingLease = ""
    pendingProvider = nil
  }
  func stop() {
    closing = true
    watch?.cancel()
    cancelPending()
    detach()
  }
  func retry(_ c: Channel? = nil, lock: Bool = false) {
    lastProblem = ""
    cancelPending()
    recovery.begin((c ?? source).id, clockNow)
    recovery.locked = lock
    playing = true
    prepare(c ?? source, reload: true)
  }
  func wrong() {
    deck.profile.blocked.insert(event.id + "/" + source.id)
    recovery.locked = false
    cancelPending()
    detach()
    if let other = deck.candidates(event, avoid: source).first {
      retry(other)
    } else {
      exhaust("No other verified source")
    }
  }
  func exhaust(_ text: String) {
    cancelPending()
    detach()
    message = lastProblem.isEmpty ? text : lastProblem
    _ = recovery.exhaust(clockNow)
    retryAt = clockNow + 30 + Double.random(in: 0...4)
  }
  func signal(_ s: Signal) {
    let action = recovery.step(s, at: clockNow)
    switch action {
    case .stay: break
    case .reduce: player.currentItem?.preferredPeakBitRate = 1_800_000
    case .refresh, .reload:
      guard !deck.profile.blocked.contains(event.id + "/" + source.id) else {
        exhaust("Source excluded")
        return
      }
      recovery.sameSource(clockNow)
      prepare(source, reload: true)
    case .alternate:
      if s != .capacity { deck.failure(source) }
      guard
        let other = deck.candidates(event, avoid: source).first(where: {
          !recovery.tried.contains($0.id)
        })
      else {
        exhaust("No other verified source • Retry")
        return
      }
      prepare(other, reload: false)
    case .exhausted:
      cancelPending()
      detach()
      message = lastProblem.isEmpty ? "Waiting to retry" : lastProblem
      retryAt = clockNow + 30 + Double.random(in: 0...4)
    }
  }
  func prepare(_ candidate: Channel, reload: Bool) {
    cancelPending()
    ended = false
    let server = candidate.url.isEmpty && candidate.kind != "demo" ? deck.hub : nil
    let version = recovery.generation
    let slot = UUID().uuidString
    let needsBreak =
      reload || (candidate.account == source.account && candidate.limit == 1)
      || deck.tiles.count >= 4 || deck.pressure || deck.pendingTile != nil
    if needsBreak { detach() }
    guard
      deck.capacity.reserve(slot, account: candidate.account, limit: candidate.limit, now: clockNow)
    else {
      exhaust("Connection limit reached")
      return
    }
    if !needsBreak { deck.pendingTile = id }
    pendingSlot = slot
    message = needsBreak && !reload ? "Reconnecting" : "Improving connection"
    work = Task { [weak self] in
      guard let self else { return }
      do {
        let url: URL
        if candidate.kind == "demo",
          let file = Bundle.main.url(forResource: candidate.id, withExtension: "mp4")
        {
          url = file
        } else if let server {
          await priorRelease?.value
          try Task.checkCancellation()
          let pair = try await server.lease(candidate.id)
          if Task.isCancelled || closing {
            release(pair.1, server)
            return
          }
          pendingLease = pair.1
          pendingProvider = server
          url = pair.0
        } else if let u = mediaURL(candidate.url) {
          url = u
        } else {
          throw SourceError.invalid
        }
        guard !Task.isCancelled, !closing else { return }
        let item = AVPlayerItem(url: url)
        item.preferredPeakBitRate = deck.bitrate(for: id)
        if !needsBreak {
          let warm = AVPlayer(playerItem: item)
          warm.isMuted = true
          pending = warm
          let until = clockNow + 10
          while item.status == .unknown && clockNow < until {
            try await Task.sleep(for: .milliseconds(120))
          }
          guard item.status == .readyToPlay else { throw SourceError.unavailable }
          warm.replaceCurrentItem(with: nil)
          pending = nil
        }
        try Task.checkCancellation()
        guard !closing, version == recovery.generation, playing, deck.active, !deck.interrupted
        else {
          cancelPending()
          return
        }
        if let until = recovery.deadline, clockNow >= until {
          exhaust("Recovery timed out")
          return
        }
        if !reload
          && (!recovery.validSwitch(clockNow, generation: version)
            || !deck.candidates(event, avoid: source, holding: slot).contains(where: {
              $0.id == candidate.id
            }))
        {
          cancelPending()
          return
        }
        if deck.pendingTile == id { deck.pendingTile = nil }
        detach()
        if !reload {
          recovery.begin(candidate.id, clockNow, switching: true)
          deck.log("Resyncing live • " + recovery.reason)
        }
        deck.capacity.release(slot)
        guard
          deck.capacity.reserve(
            id.uuidString, account: candidate.account, limit: candidate.limit, now: clockNow)
        else { throw SourceError.capacity }
        source = candidate
        lease = pendingLease
        provider = server
        pendingSlot = ""
        pendingLease = ""
        pendingProvider = nil
        recovery.managed = candidate.managed
        recovery.target = nil
        recovery.ll = false
        player.replaceCurrentItem(with: item)
        opened = clockNow
        last = 0
        progressed = false
        message = reload ? "Connecting" : "Resyncing live"
        looper = NotificationCenter.default.addObserver(
          forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
          Task { @MainActor in
            guard let self, self.player.currentItem === item else { return }
            if self.source.kind == "demo" {
              self.seek(0)
              if self.playing { self.player.play() }
            } else {
              self.ended = true
            }
          }
        }
        if let position = deck.profile.resume[candidate.id], event.coverage == .replay {
          seek(position)
        }
        if playing { player.play() }
        if caption || !language.isEmpty {
          Task {
            for characteristic in [AVMediaCharacteristic.legible, .audible] {
              if let group = try? await item.asset.loadMediaSelectionGroup(for: characteristic),
                self.player.currentItem === item
              {
                if characteristic == .legible && self.caption {
                  item.select(group.options.first, in: group)
                }
                if characteristic == .audible,
                  let match = group.options.first(where: { $0.displayName == self.language })
                {
                  item.select(match, in: group)
                }
              }
            }
          }
        }
        if url.pathExtension == "m3u8" && server == nil && candidate.limit > 1 {
          inspect(url, item)
        }
      } catch {
        guard !Task.isCancelled, !closing else { return }
        lastProblem =
          error as? SourceError == .unauthorized
          ? "Source rejected access"
          : error as? SourceError == .capacity ? "Connection limit reached" : "Source unavailable"
        cancelPending()
        if !reload {
          if error as? SourceError != .capacity { deck.failure(candidate) }
          recovery.begin(candidate.id, clockNow, switching: true)
        }
        signal(error as? SourceError == .capacity ? .capacity : .hard)
      }
    }
  }
  func inspect(_ url: URL, _ item: AVPlayerItem) {
    let slot = UUID().uuidString
    guard !deck.pressure, deck.online,
      deck.capacity.reserve(
        slot, account: source.account, limit: source.limit, now: clockNow, probe: true)
    else { return }
    probe = Task {
      defer { deck.capacity.release(slot) }
      guard let data = try? await fetch(url, limit: 262144),
        let list = try? HLS(String(decoding: data, as: UTF8.self)), player.currentItem === item,
        !Task.isCancelled
      else { return }
      recovery.target = list.target
      recovery.ll = list.part != nil
    }
  }
  func sample() {
    if closing { return }
    counter += 1
    if player.currentItem != nil {
      _ = deck.capacity.reserve(
        id.uuidString, account: source.account, limit: source.limit, now: clockNow)
    }
    if counter % 10 == 0 && !lease.isEmpty, let provider {
      let values = ["lease": lease, "state": recovery.phase.rawValue, "reason": recovery.reason]
      Task { try? await provider.send("pulse", values) }
    }
    if ended {
      signal(.ended)
      detach()
      message = "Ended"
      watch?.cancel()
      return
    }
    let interrupted = deck.interrupted || !deck.active || clockNow < deck.routeGrace
    let offline = source.kind != "demo" && deck.waitingForNetwork
    if !playing || interrupted || offline || clockNow < ignoreUntil {
      probe?.cancel()
      if !pendingSlot.isEmpty { cancelPending() }
      if recovery.phase != .exhausted {
        signal(!playing ? .pause : interrupted ? .suspend : offline ? .offline : .seek)
      }
      return
    }
    if recovery.phase == .exhausted {
      if clockNow >= retryAt { signal(.unknown) }
      return
    }
    if recovery.phase == .networkOffline && player.currentItem?.status == .failed
      && clockNow >= offlineRetry
    {
      offlineRetry = clockNow + 10
      retry(lock: recovery.locked)
      return
    }
    guard let item = player.currentItem else {
      if pendingSlot.isEmpty
        && [.suspended, .userPaused, .networkOffline, .seeking].contains(recovery.phase)
      {
        retry(lock: recovery.locked)
        return
      }
      signal(.unknown)
      return
    }
    let position = player.currentTime().seconds
    let advanced = position.isFinite && position > last + 0.08
    if position.isFinite { last = position }
    if let range = item.loadedTimeRanges.last?.timeRangeValue {
      buffer = max(0, CMTimeRangeGetEnd(range).seconds - position)
    }
    if let log = item.accessLog()?.events.last, log.observedBitrate > 0 {
      bitrate = log.observedBitrate
    }
    delay = item.currentDate().map { Date().timeIntervalSince($0) }
    if advanced {
      deck.outage.sample(domain: source.origin, stalled: false, now: clockNow)
      deck.observe(
        source, seconds: clockNow - opened, first: !progressed, log: item.accessLog()?.events.last)
      progressed = true
      signal(.progress)
      if recovery.phase == .playing {
        lastProblem = ""
        if pendingSlot != "" { cancelPending() }
        if counter % 5 == 0 { message = "" }
      }
      if event.coverage == .replay && counter % 10 == 0 {
        deck.profile.resume[source.id] = position
      }
    } else if deck.pressure && deck.audio.selected != id {
      signal(.pressure)
    } else if item.status == .failed || player.status == .failed {
      let code = item.errorLog()?.events.last?.errorStatusCode ?? 0
      let failure = (item.error ?? player.error) as NSError?
      let underlying = failure?.userInfo[NSUnderlyingErrorKey] as? NSError
      lastProblem = NativeCheck.failureMessage(
        status: code, code: underlying?.code ?? failure?.code)
      if [401, 403].contains(code) {
        signal(.auth)
      } else if [404, 410].contains(code) {
        signal(.missingSegment)
      } else if code == 429 {
        signal(.capacity)
      } else {
        signal(.hard)
      }
    } else if player.timeControlStatus == .waitingToPlayAtSpecifiedRate
      || item.isPlaybackBufferEmpty || (buffer ?? 9) < 0.25
    {
      if progressed {
        if recovery.continuous >= 2 {
          deck.outage.sample(domain: source.origin, stalled: true, now: clockNow)
        }
        if deck.waitingForNetwork {
          signal(.offline)
          return
        }
        deck.stall(source)
      }
      signal(.waiting)
    } else {
      if player.rate == 0 { player.play() }
      signal(.unknown)
    }
  }
}
