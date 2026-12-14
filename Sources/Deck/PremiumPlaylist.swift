import Foundation

enum PremiumPlaylist {
  static let account = "streameast-iptv"
  static let setup = URL(string: "https://auth.streamea.st/my-account/?tab=iptv")!

  static func address(_ input: String) -> URL? {
    let value = input.clean
    guard value.utf8.count <= 8192, !value.contains(where: \.isWhitespace),
      let url = mediaURL(value), url.scheme == "https", url.host?.isEmpty == false,
      url.fragment == nil
    else { return nil }
    return url
  }

  static func channels(_ data: Data, from url: URL) throws -> [Channel] {
    let text = String(decoding: try expand(data), as: UTF8.self)
      .trimmingCharacters(
        in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
    guard text.hasPrefix("#EXTM3U"), text.contains("#EXTINF:"),
      !text.contains("#EXT-X-STREAM-INF:"), !text.contains("#EXT-X-TARGETDURATION:")
    else { throw SourceError.invalid }
    let rows = try Playlist.parse(text, account: account, base: url, limit: 5).filter {
      address($0.url) != nil && $0.url != url.absoluteString
        && !$0.name.localizedCaseInsensitiveContains("://")
        && !$0.group.localizedCaseInsensitiveContains("://")
    }
    guard !rows.isEmpty else { throw SourceError.invalid }
    return rows
  }

  // Rank only for the manual picker. A channel title alone never authorizes
  // automatic playback, an event mapping or switching to a backup channel.
  struct Choice: Identifiable {
    let channel: Channel
    let keywords: String
    let suggested: Bool
    var id: String { channel.id }
  }
  static func choices(_ channels: [Channel], teams: [String], zone: Bool) -> [Choice] {
    let names = Set(teams.map(\.norm).filter { !$0.isEmpty })
    var matches = [Choice]()
    var sports = [Choice]()
    var others = [Choice]()
    for channel in channels {
      let group = channel.group.norm
      let title = " " + channel.name.norm + " "
      let suggested =
        zone
        ? RedZone.station(channel)
        : names.count == 2 && names.allSatisfy { title.contains(" " + $0 + " ") }
          && !["replay", "highlights", "recap"].contains { title.contains(" " + $0 + " ") }
      let row = Choice(channel: channel, keywords: group + title, suggested: suggested)
      if suggested {
        matches.append(row)
      } else if group.contains("streameast") || group.contains("sport") {
        sports.append(row)
      } else {
        others.append(row)
      }
    }
    return matches + sports + others
  }
}
