import SwiftUI

struct Wall: View {
  @EnvironmentObject var deck: Deck
  @State var menu: Tile?
  @FocusState var selected: UUID?
  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()
      VStack {
        HStack {
          Button("Add game") {
            deck.adding = true
            deck.showPlayer = false
          }.disabled(deck.tiles.count >= 4)
          Button("Save layout") { deck.profile.saved = deck.tiles.map { $0.event.id } }
          if deck.expanded != nil { Button("Return to grid") { deck.expanded = nil } }
          Button("Stop Playback") { deck.stopAll() }
        }
        LazyVGrid(
          columns: Array(
            repeating: GridItem(.flexible(), spacing: 18),
            count: deck.tiles.count > 1 && deck.expanded == nil ? 2 : 1), spacing: 18
        ) {
          ForEach(deck.tiles) { tile in
            if deck.expanded == nil || deck.expanded == tile.id {
              TileView(
                tile: tile, audible: deck.focusAudio == tile.id, focused: selected == tile.id
              ) {
                menu = tile
              }.focused($selected, equals: tile.id)
            }
          }
        }
        .frame(maxWidth: deck.expanded != nil || deck.tiles.count == 1 ? 1450 : 1580)
        Text("Select for source & audio  •  Play/Pause controls the focused game").font(.caption)
          .foregroundStyle(.secondary)
      }
    }.sheet(item: $menu) { t in TileMenu(tile: t) }
      .onExitCommand {
        if deck.expanded != nil { deck.expanded = nil } else { deck.showPlayer = false }
      }
  }
}
struct TileView: View {
  @EnvironmentObject var deck: Deck
  @ObservedObject var tile: Tile
  let audible: Bool, focused: Bool, action: () -> Void
  var body: some View {
    Button(action: action) {
      ZStack(alignment: .bottomLeading) {
        Video(player: tile.player).aspectRatio(16 / 9, contentMode: .fit)
        LinearGradient(
          colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom)
        VStack(alignment: .leading) {
          if !tile.message.isEmpty { Text(tile.message).foregroundStyle(Color.ember) }
          Label(
            tile.event.label(deck.profile.spoilers),
            systemImage: audible ? "speaker.wave.2.fill" : "speaker.slash"
          ).lineLimit(1)
          Text(
            tile.source.kind == "demo"
              ? "SYNTHETIC DEMO"
              : tile.event.coverage.rawValue.uppercased() + "  •  "
                + (tile.delay.map { "\(Int($0))s behind" } ?? "Delay unknown")
          ).font(.caption).foregroundStyle(Color.sea)
        }.padding(24)
      }.aspectRatio(16 / 9, contentMode: .fit).overlay(
        Rectangle().stroke(focused ? Color.white : audible ? Color.sea : .clear, lineWidth: 5))
    }.buttonStyle(.plain).onPlayPauseCommand { tile.toggle() }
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
          deck.adding = true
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
