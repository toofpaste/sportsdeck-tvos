import SwiftUI

struct Wall: View {
  @EnvironmentObject var deck: Deck
  #if DEBUG && targetEnvironment(simulator)
    @EnvironmentObject private var picture: PhonePictureInPicture
  #endif
  @State private var menu: Tile?
  @State private var controls = true
  @State private var saved = false

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()
      GeometryReader { frame in
        let tiles = deck.tiles.filter { deck.expanded == nil || $0.id == deck.expanded }
        let columns = tiles.count > 1 ? 2 : 1
        let rows = tiles.count > 2 ? 2 : 1
        let w = (frame.size.width - CGFloat(columns - 1) * 4) / CGFloat(columns)
        let h = (frame.size.height - CGFloat(rows - 1) * 4) / CGFloat(rows)
        VStack(spacing: 4) {
          ForEach(0..<rows, id: \.self) { row in
            HStack(spacing: 4) {
              ForEach(Array(tiles.dropFirst(row * columns).prefix(columns))) { tile in
                TileView(
                  tile: tile, audible: deck.focusAudio == tile.id, controls: controls,
                  fullscreen: tiles.count == 1 && menu == nil && deck.showPlayer
                    && !deck.usingWebPlayer,
                  tap: {
                    if !controls || tiles.count == 1 { controls.toggle() }
                    if tiles.count > 1 { deck.listen(tile.id) }
                  },
                  menu: { menu = tile }
                )
                .frame(width: w, height: h)
              }
            }
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      if controls {
        VStack {
          HStack(spacing: 10) {
            Button {
              deck.showPlayer = false
            } label: {
              Label("Browse", systemImage: "chevron.left")
            }
            Spacer()
            if deck.expanded != nil {
              Button("Return to grid") { deck.expanded = nil }
            } else if deck.tiles.count < 4 {
              Button("Add game") {
                deck.adding = true
                deck.showPlayer = false
              }.buttonStyle(DeckButton(primary: true))
            }
            Button(saved ? "Saved" : "Save layout") {
              deck.profile.saved = deck.tiles.map { $0.event.id }
              saved = true
            }
            Button("Stop Playback") { deck.stopAll() }
            Button {
              controls = false
            } label: {
              Image(systemName: "eye.slash")
            }
            .accessibilityLabel("Hide controls")
            #if DEBUG && targetEnvironment(simulator)
              .accessibilityValue(picture.testHandoff)
            #endif
          }.lineLimit(1).minimumScaleFactor(0.78)
          Spacer()
        }
        .padding(.horizontal, 6).padding(.top, 4).buttonStyle(DeckButton())
      }
    }
    .statusBarHidden()
    .persistentSystemOverlays(.hidden)
    .sheet(item: $menu) { t in
      NavigationStack {
        TileMenu(tile: t)
          .navigationTitle("Playback & feeds").navigationBarTitleDisplayMode(.inline)
          .toolbar { Button("Done") { menu = nil } }
      }
    }
    .onChange(of: deck.tiles.map(\.id)) { _, _ in saved = false }
    .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
  }
}

struct TileView: View {
  @EnvironmentObject var deck: Deck
  @ObservedObject var tile: Tile
  let audible: Bool, controls: Bool, fullscreen: Bool
  let tap: () -> Void, menu: () -> Void
  var body: some View {
    ZStack(alignment: .bottom) {
      Button(action: tap) {
        PhoneVideo(tile: tile, fullscreen: fullscreen).allowsHitTesting(false)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color.black).contentShape(Rectangle())
      }
      .accessibilityIdentifier("tile-" + tile.event.id)
      .accessibilityLabel(tile.event.label(deck.profile.spoilers))
      .accessibilityValue((audible ? "Sound on" : "Muted") + " • " + tile.recovery.phase.rawValue)
      if controls {
        HStack(spacing: 5) {
          Button {
            tile.toggle()
          } label: {
            Image(systemName: tile.playing ? "pause.fill" : "play.fill").frame(
              width: 44, height: 44)
          }.accessibilityLabel(tile.playing ? "Pause" : "Play")
          VStack(alignment: .leading, spacing: 3) {
            Text(tile.event.label(deck.profile.spoilers)).font(.subheadline.bold())
            Text(tile.message.isEmpty ? subtitle : tile.message)
              .font(.caption2.bold()).foregroundStyle(
                tile.message.isEmpty ? Color.sea : Color.ember)
          }.lineLimit(1)
          Spacer(minLength: 0)
          Button {
            deck.listen(audible ? nil : tile.id)
          } label: {
            Image(systemName: audible ? "speaker.wave.2.fill" : "speaker.slash.fill")
              .frame(width: 44, height: 44).foregroundStyle(audible ? Color.sea : .white)
          }.accessibilityLabel(audible ? "Mute" : "Listen here")
          Button(action: menu) {
            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
          }.accessibilityLabel("Playback options")
        }
        .background(
          LinearGradient(
            colors: [.clear, .black.opacity(0.9)], startPoint: .top, endPoint: .bottom))
      } else if tile.recovery.phase == .exhausted {
        Text(tile.message).font(.caption).padding(8).background(.thinMaterial, in: Capsule())
          .allowsHitTesting(false)
      }
    }
    .buttonStyle(.plain)
    .overlay(
      Rectangle().strokeBorder(
        audible && deck.tiles.count > 1 && deck.expanded == nil
          ? Color.sea : .clear, lineWidth: 2
      ).allowsHitTesting(false))
  }
  var subtitle: String {
    if tile.source.kind == "demo" { return "SYNTHETIC DEMO" }
    return tile.event.coverage.rawValue.uppercased() + "  •  "
      + (tile.delay.map { "\(Int($0))s behind" } ?? "Delay unknown")
  }
}
struct TileMenu: View {
  @EnvironmentObject var deck: Deck
  @Environment(\.dismiss) var dismiss
  @ObservedObject var tile: Tile
  var body: some View {
    List {
      Section(tile.event.label(deck.profile.spoilers)) {
        Button(tile.playing ? "Pause" : "Play") { tile.toggle() }
        Button(deck.focusAudio == tile.id ? "Mute" : "Listen here") {
          deck.listen(deck.focusAudio == tile.id ? nil : tile.id)
        }
        Button("Expand / return") {
          deck.expanded = deck.expanded == nil ? tile.id : nil
          dismiss()
        }
        Button("Move to first") {
          if let i = deck.tiles.firstIndex(where: { $0.id == tile.id }) { deck.tiles.swapAt(0, i) }
          dismiss()
        }
        Button("Replace game") {
          dismiss()
          deck.close(tile)
          deck.adding = true
          deck.showPlayer = false
        }
        Button("Audio • " + (tile.language.isEmpty ? "Default" : tile.language)) {
          Task { await tile.tracks(.audible) }
        }
        Button(tile.caption ? "Captions • On" : "Captions • Off") {
          Task { await tile.tracks(.legible) }
        }
        Button("Close tile") {
          dismiss()
          deck.close(tile)
          deck.adding = false
        }
      }
      Section("Sources") {
        Button(
          tile.recovery.locked ? "Locked • return to Auto" : "Auto • lock until you return to Auto"
        ) { tile.recovery.locked.toggle() }
        Text("Lock retries this feed only. Prefer influences future starts.")
        Button("Retry") { tile.retry(lock: tile.recovery.locked) }
        Button("Wrong game") {
          tile.wrong()
          dismiss()
        }
        Button("Prefer this source") { deck.profile.preferred.insert(tile.source.id) }
        ForEach(deck.options(tile.event), id: \.0.id) { channel, rank in
          Button(channel.name + " • " + String(describing: rank)) {
            tile.retry(channel, lock: true)
            dismiss()
          }
        }
      }
      Section("Health") {
        Text(tile.recovery.phase.rawValue + " • " + tile.recovery.reason)
        Text(
          tile.bitrate.map { String(format: "Observed %.1f Mbps", $0 / 1e6) }
            ?? "Throughput unavailable")
        Text(tile.buffer.map { String(format: "Buffer %.1f s", $0) } ?? "Buffer unavailable")
        Text(
          "\(tile.recovery.stats(at:clockNow).count) incidents • \(tile.source.managed ? "Server recovery first":"Local recovery")"
        )
      }
    }
  }
}
