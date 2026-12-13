import SwiftUI

struct Guide: View {
  @EnvironmentObject var deck: Deck
  @EnvironmentObject var routes: Routes
  @State private var favorites = false
  @State private var sport = "All"

  var body: some View {
    let now = deck.now
    let start = floor(now / 1800) * 1800
    let byChannel = Dictionary(grouping: deck.data.events, by: \.channel)
    let channels = deck.data.channels.filter { c in
      (!favorites || deck.profile.favorites.contains(c.name))
        && (sport == "All" || byChannel[c.id]?.contains { $0.section == sport } == true)
    }
    GeometryReader { proxy in
      let nameWidth = min(170, proxy.size.width * 0.23)
      let timeline = max(1, proxy.size.width - nameWidth)
      ScrollViewReader { reader in
        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Button("Jump to now") { reader.scrollTo("now", anchor: .top) }
            Button(favorites ? "★ Favorites" : "All channels") { favorites.toggle() }
            Menu {
              Picker("Sport", selection: $sport) {
                ForEach(["All"] + deck.profile.order, id: \.self) { Text($0) }
              }
            } label: {
              Label(sport, systemImage: "line.3.horizontal.decrease.circle").lineLimit(1)
            }
            Spacer()
            if deck.busy { ProgressView() }
            Button("Refresh") { Task { await deck.refresh() } }
          }
          HStack(spacing: 0) {
            Text("Channel").frame(width: nameWidth, alignment: .leading)
            ForEach(0..<4) { n in
              Text(Date(timeIntervalSince1970: start + Double(n) * 1800), style: .time)
                .frame(width: timeline / 4, alignment: .leading)
            }
          }.font(.caption.bold()).foregroundStyle(Color.sea)
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
              Color.clear.frame(height: 1).id("now")
              if channels.isEmpty {
                Text("No matching channels").foregroundStyle(.secondary).padding()
              }
              ForEach(channels) { c in
                HStack(spacing: 0) {
                  Button {
                    deck.watch(channel: c)
                  } label: {
                    Text(channelTitle(c, deck.profile.spoilers))
                      .font(.subheadline.bold()).lineLimit(2)
                      .padding(.trailing, 6).frame(
                        width: nameWidth, height: 50, alignment: .leading
                      )
                      .contentShape(Rectangle())
                  }.contextMenu { Button("Toggle favorite") { deck.toggleFavorite(c.name) } }
                  programs(byChannel[c.id] ?? [], start: start, width: timeline)
                }.buttonStyle(.plain)
              }
            }
          }
        }
      }
    }.padding(.horizontal, 16)
  }

  private func programs(_ rows: [Event], start: Double, width: CGFloat) -> some View {
    let scale = width / 7200
    let visible = rows.filter { $0.start < start + 7200 && $0.end > start }
    return ZStack(alignment: .leading) {
      Color.white.opacity(0.04)
      if visible.isEmpty {
        Text("Guide unavailable").font(.caption).foregroundStyle(.secondary).padding(10)
      }
      ForEach(visible) { event in
        let x = max(0, event.start - start) * scale
        let size = max(1, min(width, (event.end - start) * scale) - x - 2)
        Button {
          routes.open(.game(event))
        } label: {
          Text(event.label(deck.profile.spoilers))
            .font(.caption.bold()).lineLimit(2).padding(.horizontal, min(8, size / 4))
            .frame(width: size, height: 50, alignment: .leading)
            .background(
              event.current(deck.now) ? Color.sea.opacity(0.14) : .white.opacity(0.06),
              in: RoundedRectangle(cornerRadius: 6)
            )
            .clipped()
        }.offset(x: x)
      }
      Rectangle().fill(Color.ember).frame(width: 2)
        .offset(x: (deck.now - start) * scale).allowsHitTesting(false)
    }.frame(width: width, height: 50).clipped()
  }
}
