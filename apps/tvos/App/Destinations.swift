import CoreImage.CIFilterBuiltins
import SwiftUI

struct Leagues: View {
  @EnvironmentObject var deck: Deck
  @State var selected = "NFL"
  @State var filter = ""
  var body: some View {
    HStack(alignment: .top, spacing: 36) {
      List(deck.profile.order, id: \.self) { league in
        Button(league) {
          selected = league
          filter = ""
        }
      }.frame(width: 465)
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          Text(selected).font(.largeTitle.bold())
          if selected == "NFL" { RedZoneButton().padding(.horizontal, 24) }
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
            events: deck.liveGames(rows))
          EventRail(
            title: "Upcoming & schedule",
            events: rows.filter { $0.end > deck.now && !$0.current(deck.now) })
          ChannelRail(
            title: "Channels",
            channels: deck.data.channels.filter {
              $0.group.localizedCaseInsensitiveContains(selected)
            })
          Button("Move to top") {
            deck.profile.order.removeAll { $0 == selected }
            deck.profile.order.insert(selected, at: 0)
          }
        }.padding(30)
      }
    }
  }
}
struct Guide: View {
  @EnvironmentObject var deck: Deck
  @State var favorites = false
  @State var sport = "All"
  var body: some View {
    let now = deck.now
    let byChannel = Dictionary(grouping: deck.data.events, by: \.channel)
    let start = floor(now / 1800) * 1800
    ScrollViewReader { reader in
      VStack(alignment: .leading) {
        HStack {
          Button("Jump to now") { reader.scrollTo("now", anchor: .top) }
          Button(favorites ? "★ Favorites" : "All channels") { favorites.toggle() }
          Button("Filter • " + sport) {
            let list = ["All"] + deck.profile.order
            sport = list[((list.firstIndex(of: sport) ?? 0) + 1) % list.count]
          }
          Button("Refresh") { Task { await deck.refresh() } }
        }
        HStack(spacing: 0) {
          Text("Channel").frame(width: 380, alignment: .leading)
          ForEach(0..<4) { n in
            Text(Date(timeIntervalSince1970: start + Double(n) * 1800), style: .time).frame(
              width: 315, alignment: .leading)
          }
        }
        .font(.caption.bold()).padding(.leading, 30)
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 26) {
            Color.clear.frame(height: 1).id("now")
            ForEach(deck.data.channels) { c in
              let events = byChannel[c.id] ?? []
              if (!favorites || deck.profile.favorites.contains(c.name))
                && (sport == "All" || events.contains { $0.section == sport })
              {
                HStack(spacing: 0) {
                  Button {
                    deck.watch(channel: c)
                  } label: {
                    Text(
                      deck.profile.spoilers
                        && (c.community || ["web", "recording", "addon"].contains(c.kind))
                        ? c.group : c.name
                    ).lineLimit(1).frame(width: 270)
                  }
                  .frame(width: 380, alignment: .leading)
                  .contextMenu { Button("Toggle favorite") { deck.toggleFavorite(c.name) } }
                  ZStack(alignment: .leading) {
                    Color.white.opacity(0.04)
                    if events.isEmpty { Text("Guide unavailable").padding() }
                    ForEach(events.filter { $0.start < start + 7200 && $0.end > start }) { e in
                      GuideCell(
                        event: e,
                        width: max(
                          65, (min(start + 7200, e.end) - max(start, e.start)) * 0.175 - 10)
                      )
                      .offset(x: max(0, e.start - start) * 0.175)
                    }
                    Rectangle().fill(Color.ember).frame(width: 3).offset(x: (now - start) * 0.175)
                      .allowsHitTesting(false)
                  }.frame(width: 1260, height: 106)
                }.focusSection()
              }
            }
          }.padding(30)
        }
      }.padding(.horizontal, 40)
    }
  }
}
struct GuideCell: View {
  @EnvironmentObject var deck: Deck
  let event: Event, width: Double
  @State var details = false
  var body: some View {
    Button {
      details = true
    } label: {
      Text(event.label(deck.profile.spoilers)).font(.caption).lineLimit(2).frame(
        width: max(20, width - 56), height: 56)
    }
    .sheet(isPresented: $details) { EventDetail(event: event) }
  }
}
struct Library: View {
  @EnvironmentObject var deck: Deck
  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading) {
        Heading(title: "Library")
        if !deck.profile.saved.isEmpty {
          Button("Restore multiview") { deck.restore() }.padding(40)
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
        ).font(.caption).padding(40)
      }
    }
  }
}
struct Search: View {
  @EnvironmentObject var deck: Deck
  @State var query = ""
  var body: some View {
    ScrollView {
      TextField("Find a team, event or channel", text: $query).padding(40)
      if !query.clean.isEmpty
        && "nflredzone".contains(query.norm.replacingOccurrences(of: " ", with: ""))
      {
        RedZoneButton().padding(.horizontal, 40)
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
struct QR: View {
  var address: String
  var body: some View {
    let filter = CIFilter.qrCodeGenerator()
    let image: CGImage? = {
      filter.message = Data(address.utf8)
      guard let out = filter.outputImage else { return nil }
      return CIContext().createCGImage(out, from: out.extent)
    }()
    if let image {
      Image(decorative: image, scale: 1).interpolation(.none).resizable().frame(
        width: 240, height: 240
      ).padding().background(.white)
    }
  }
}
struct Settings: View {
  @EnvironmentObject var deck: Deck
  @State var form = Source()
  @State var address = ""
  @State var code = ""
  @State var diagnostic = ""
  @State private var browser = false
  var body: some View {
    HStack(alignment: .top) {
      Form {
        Section("StreamEast Premium") {
          PremiumButton(settings: true)
          PremiumButton(settings: true, playlist: true)
        }
        Section("Phone & computer") {
          TextField("Hub address including port", text: $address)
          SecureField("One-use code", text: $code)
          Button("Pair") {
            Task {
              await deck.pair(address, code)
              code = ""
            }
          }
          if let hub = deck.hub {
            QR(address: hub.root.absoluteString)
            Button("Unpair") {
              try? Vault.put("hub", Data())
              deck.hub = nil
              Task { await deck.refresh() }
            }
          }
        }
        Section("Direct sources") {
          Picker("Type", selection: $form.kind) {
            ForEach(["M3U", "Xtream", "Stream"], id: \.self) { Text($0) }
          }
          TextField("Name", text: $form.name)
          SecureField("HTTPS address", text: $form.url)
          if form.kind == "Xtream" {
            TextField("Username", text: $form.user)
            SecureField("Password", text: $form.password)
          }
          SecureField("Optional XMLTV URL", text: $form.guide)
          Button("Connections • \(form.limit)") { form.limit = form.limit % 8 + 1 }
          Button("Save and refresh") {
            let items = deck.sources.filter { $0.id != form.id } + [form]
            form = Source()
            Task { await deck.updateSources(items) }
          }.disabled(mediaURL(form.url) == nil || form.name.clean.isEmpty)
          ForEach(deck.sources) { src in
            Button(src.name) { form = src }
            Button(src.enabled ? "Disable" : "Enable") {
              var s = src
              s.enabled.toggle()
              Task { await deck.updateSources(deck.sources.filter { $0.id != src.id } + [s]) }
            }
            Button("Remove " + src.name) {
              Task { await deck.updateSources(deck.sources.filter { $0.id != src.id }) }
            }
          }
        }
      }
      Form {
        Section("Viewing") {
          Toggle("Find public sports automatically", isOn: $deck.autoFind)
            .onChange(of: deck.autoFind) { _, _ in Task { await deck.refresh() } }
          Text(
            "Fetches public channels, U.S. guide data and NBA, NFL, NHL and MLB schedules. A listing doesn’t guarantee a feed."
          ).font(.caption)
          Toggle("Hide spoilers", isOn: $deck.profile.spoilers)
          Toggle("Synthetic demo", isOn: $deck.profile.demo).onChange(of: deck.profile.demo) {
            _, _ in Task { await deck.refresh() }
          }
          if deck.autoFind {
            Text(deck.webStatus.isEmpty ? "Checking StreamEast games…" : deck.webStatus)
              .font(.caption).foregroundStyle(Color.sea)
          }
          Button("Refresh guide") {
            Task { await deck.updateMatches() }
            Task { await deck.refresh() }
          }
          ForEach(deck.profile.favorites, id: \.self) { name in
            Button("★ " + name + " • Remove") { deck.toggleFavorite(name) }
          }
        }
        Section("Recovery patience") {
          Button("Sustained • \(Int(deck.profile.patience.sustained)) seconds") {
            let next = deck.profile.patience.sustained + 2
            deck.profile.patience.sustained = next > 30 ? 12 : next
          }
          Button("Incidents • \(deck.profile.patience.incidents) in 120s") {
            let n = deck.profile.patience.incidents
            deck.profile.patience.incidents = n == 6 ? 3 : n + 1
          }
          Button("Total • \(Int(deck.profile.patience.total)) seconds") {
            let n = deck.profile.patience.total
            deck.profile.patience.total = n == 30 ? 12 : n + 2
          }
          Button("Patient defaults") { deck.profile.patience = Patience() }
        }
        Section("Community directories") { CommunityButton() }
        Section("Experimental") {
          Button("Open a video page") { browser = true }.sheet(isPresented: $browser) {
            ExperimentalBrowser()
          }
        }
        Section("Diagnostics") {
          Text(
            "\(UIDevice.current.model) • tvOS \(UIDevice.current.systemVersion) • SportsDeck 0.1.0")
          Text("\(deck.tiles.count) streams • \(deck.pressure ? "Reducing load":"Normal")")
          ForEach(deck.history.indices, id: \.self) { index in Text(deck.history[index]) }
          if let hub = deck.hub {
            Button("Send redacted diagnostics") {
              Task {
                do {
                  try await hub.send(
                    "diagnostics", ["events": deck.history.joined(separator: "\n")])
                  diagnostic = "Sent"
                } catch { diagnostic = "Unavailable" }
              }
            }
            Text(diagnostic)
          }
        }
      }
    }
  }
}
