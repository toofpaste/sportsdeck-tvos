import SwiftUI

struct Leagues: View {
  @EnvironmentObject var deck: Deck
  @State var selected = "NFL"
  @State var filter = ""
  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      List(deck.profile.order, id: \.self) { league in
        Button(league) {
          selected = league
          filter = ""
        }
        .foregroundStyle(selected == league ? Color.sea : .white)
        .font(.subheadline.weight(selected == league ? .bold : .medium))
        .listRowBackground(selected == league ? Color.sea.opacity(0.10) : Color.clear)
      }.frame(width: 166).listStyle(.plain).scrollContentBackground(.hidden).buttonStyle(.automatic)
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Text(selected).font(.title2.bold())
            Spacer()
            if deck.profile.order.first != selected {
              Button("Move to top") {
                deck.profile.order.removeAll { $0 == selected }
                deck.profile.order.insert(selected, at: 0)
              }
            }
          }
          if selected == "NFL" { RedZoneButton() }
          TextField("Competition, conference, round or team", text: $filter)
          let rows = deck.listings.filter {
            $0.section == selected
              && (filter.isEmpty
                || [$0.title, $0.stage, $0.division, $0.league].joined(separator: " ")
                  .localizedCaseInsensitiveContains(filter))
          }
          if deck.missingSchedules.contains(selected) {
            Label(
              "\(selected) schedule unavailable • Showing saved listings and guide data",
              systemImage: "wifi.exclamationmark"
            )
            .font(.caption)
          } else if rows.isEmpty {
            Text(
              deck.listings.isEmpty
                ? "Schedule unavailable"
                : deck.listings.contains(where: { $0.section == selected })
                  ? "No events scheduled" : "Not covered by this data provider")
          }
          EventRail(
            title: "Live Now",
            events: deck.data.liveListings(rows, at: deck.now, favorite: deck.favorite))
          EventRail(
            title: "Upcoming & schedule",
            events: rows.filter { $0.end > deck.now && !$0.current(deck.now) })
          ChannelRail(
            title: "Channels",
            channels: deck.data.channels.filter {
              $0.group.localizedCaseInsensitiveContains(selected)
            })
        }.padding(.trailing, 12)
      }.id(selected)
    }
  }
}
struct Library: View {
  @EnvironmentObject var deck: Deck
  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading) {
        Heading(title: "Library").padding(.horizontal)
        if !deck.profile.saved.isEmpty {
          Button("Restore multiview") { deck.restore() }.padding(16)
        }
        EventRail(
          title: "Reminders",
          events: deck.listings.filter { deck.profile.reminders.contains($0.id) })
        EventRail(title: "Favorites", events: deck.listings.filter { deck.favorite($0) })
        ChannelRail(
          title: "Personal channels", channels: deck.data.channels.filter { $0.kind == "tunarr" })
        ChannelRail(
          title: "Recordings and replays",
          channels: deck.data.channels.filter { ["recording", "web", "addon"].contains($0.kind) })
        Text(
          "Manage recordings and storage on your paired companion. Reminders appear while SportsDeck is open."
        ).font(.caption).padding(16)
      }
    }
  }
}
struct Search: View {
  @EnvironmentObject var deck: Deck
  @State var query = ""
  var body: some View {
    ScrollView {
      TextField("Find a team, event or channel", text: $query).padding(16)
      if !query.clean.isEmpty
        && "nflredzone".contains(query.norm.replacingOccurrences(of: " ", with: ""))
      {
        RedZoneButton().padding(.horizontal, 16)
      }
      if query.clean.isEmpty {
        Text("Search your guide and connected sources.").foregroundStyle(.secondary)
      } else if !deck.listings.contains(where: { $0.title.localizedCaseInsensitiveContains(query) })
        && !deck.data.channels.contains(where: { $0.name.localizedCaseInsensitiveContains(query) })
      {
        Text("No matching events or channels.").foregroundStyle(.secondary)
      }
      EventRail(
        title: "Events",
        events: deck.listings.filter {
          !query.isEmpty && $0.title.localizedCaseInsensitiveContains(query)
        })
      ChannelRail(
        title: "Channels",
        channels: deck.data.channels.filter {
          !query.isEmpty && $0.name.localizedCaseInsensitiveContains(query)
        })
    }
  }
}
