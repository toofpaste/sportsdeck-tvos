import SwiftUI

// The user supplies the provider's own IPTV link directly on their TV. The
// website, companion and public server player never receive it from this view.
enum PremiumLink {
  private static let item = "se.playlist"
  static var saved: URL? {
    guard let bytes = Vault.get(item) else { return nil }
    return PremiumPlaylist.address(String(decoding: bytes, as: UTF8.self))
  }
  static func store(_ url: URL?) throws {
    try Vault.put(item, Data((url?.absoluteString ?? "").utf8))
  }
  static func load(_ url: URL, teams: [String], zone: Bool) async throws -> [PremiumPlaylist.Choice]
  {
    let data = try await fetch(url, timeout: 25)
    try Task.checkCancellation()
    let channels = try PremiumPlaylist.channels(data, from: url)
    return PremiumPlaylist.choices(channels, teams: teams, zone: zone)
  }
}

struct PremiumPlaylistView: View {
  let teams: [String]
  let zone: Bool
  let finish: (PremiumExit) -> Void
  @EnvironmentObject private var deck: Deck
  @State private var input = ""
  @State private var query = ""
  @State private var rows = [PremiumPlaylist.Choice]()
  @State private var request = UUID()
  @State private var limit = 80
  @State private var saved = false
  @State private var loading = true
  @State private var message = ""
  @State private var confirmRemoval = false
  @FocusState private var field: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Premium playlist").font(.title2.bold())
        Spacer()
        if saved && !loading {
          Button("Refresh") { request = UUID() }
          Button("Remove playlist") { confirmRemoval = true }
        }
      }.playlistFocus()
      if !message.isEmpty {
        Text(message).foregroundStyle(Color.ember).font(.caption)
      }
      if loading {
        Spacer()
        ProgressView("Loading your Premium playlist…").frame(maxWidth: .infinity)
        Spacer()
      } else if rows.isEmpty {
        setup
      } else {
        picker
      }
    }
    .task(id: request) { await load() }
    .alert("Remove this device’s playlist?", isPresented: $confirmRemoval) {
      Button("Remove", role: .destructive) {
        do {
          try PremiumLink.store(nil)
          rows = []
          saved = false
          query = ""
          input = ""
          message = ""
        } catch { message = "Unable to clear the playlist in Keychain." }
      }
      Button("Cancel", role: .cancel) {}
    }
  }

  private var setup: some View {
    #if os(tvOS)
      HStack(spacing: 64) {
        QR(address: PremiumPlaylist.setup.absoluteString).padding(12).background(.white)
        VStack(alignment: .leading, spacing: 24) {
          Text("Play directly on Apple TV").font(.headline).foregroundStyle(Color.sea)
          Text("1. Scan with iPhone and sign in with Google. Open My Account → IPTV.")
          Text("2. Copy the M3U + HLS playlist link. Keep it private.")
          Text("3. Select the field below. Paste using the Apple TV keyboard on your iPhone.")
          entry
          Text("Saved in this TV’s Keychain after the playlist loads. No extra device code needed.")
            .font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: 1160, alignment: .leading)
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusSection().onAppear { field = true }
    #else
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Text(
            "Open My Account → IPTV and copy your M3U + HLS link. Paste it here to save it in this iPhone’s Keychain."
          )
          .font(.subheadline)
          Link("Open StreamEast IPTV", destination: PremiumPlaylist.setup)
          entry
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
    #endif
  }

  @ViewBuilder private var entry: some View {
    SecureField("Personal HTTPS playlist link", text: $input)
      .textInputAutocapitalization(.never).autocorrectionDisabled()
      .focused($field).privacySensitive().accessibilityIdentifier("premium-url")
    Button("Connect playlist") { request = UUID() }
      .disabled(input.clean.isEmpty)
  }

  private var picker: some View {
    let term = query.norm
    let visible = rows.lazy.filter { term.isEmpty || $0.keywords.contains(term) }.prefix(limit + 1)
    return VStack(alignment: .leading, spacing: 16) {
      TextField("Find a team, league or channel", text: $query)
        .accessibilityIdentifier("premium-search")
        .onChange(of: query) { _, _ in limit = 80 }
      if visible.isEmpty {
        Text("No results. Search for one team or clear the search.")
        Spacer()
      } else {
        List {
          ForEach(Array(visible.prefix(limit))) { item in
            Button {
              finish(.channel(item.channel))
            } label: {
              HStack {
                Image(systemName: "play.fill")
                Text(item.channel.name).lineLimit(2)
                Spacer()
                Text(item.suggested ? "Suggested" : item.channel.group)
                  .font(.caption).lineLimit(1)
              }
            }.accessibilityIdentifier("premium-channel")
          }
          if visible.count > limit { Button("Show more") { limit += 80 } }
        }
      }
    }.playlistFocus()
  }

  private func load() async {
    let existing = deck.testing ? nil : PremiumLink.saved
    saved = existing != nil
    let value = input.clean
    input = ""
    message = ""
    loading = true
    defer { if !Task.isCancelled { loading = false } }
    if deck.testing {
      #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--premium-playlist") {
          let sample = Channel(
            id: "demo1", account: "fixture", name: "North Stars vs City Waves",
            guide: "", group: "Sports", url: "", kind: "demo")
          rows = PremiumPlaylist.choices([sample], teams: teams, zone: zone)
        }
      #endif
      return
    }
    guard let url = value.isEmpty ? existing : PremiumPlaylist.address(value) else {
      if !value.isEmpty { message = "Paste the complete HTTPS link from My Account → IPTV." }
      return
    }
    do {
      let result = try await PremiumLink.load(url, teams: teams, zone: zone)
      try Task.checkCancellation()
      if existing != url {
        do {
          try PremiumLink.store(url)
          saved = true
          finish(.home)
          return
        } catch { message = "Playlist available for this visit only. Keychain is unavailable." }
      }
      rows = result
      limit = 80
    } catch {
      guard !Task.isCancelled else { return }
      switch error as? SourceError {
      case .unauthorized:
        message =
          "StreamEast declined this link. Check your subscription and copy a current playlist."
      case .capacity: message = "StreamEast is busy. Close an unused stream and try again later."
      case .invalid: message = "No compatible channels found. Copy the M3U + HLS playlist link."
      default: message = "Couldn’t load the playlist. Check your connection and the M3U + HLS link."
      }
    }
  }
}

extension View {
  @ViewBuilder fileprivate func playlistFocus() -> some View {
    #if os(tvOS)
      focusSection()
    #else
      self
    #endif
  }
}
