import Foundation

extension StreamEast {
  // Independent of WebKit. This disposable session never gets the device login.
  static func publicSchedule(host: String) async -> [Listing] {
    guard hosts.contains(host) else { return [] }
    let index = home(host)
    let config = URLSessionConfiguration.ephemeral
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForResource = 8
    let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    do {
      var current = index
      let deadline = Date().addingTimeInterval(8)
      // One anonymous round trip at most: index → handoff → connect → index.
      for _ in 0..<4 {
        let remaining = deadline.timeIntervalSinceNow
        guard remaining > 0, !Task.isCancelled else { return [] }
        var request = URLRequest(url: current, timeoutInterval: remaining)
        request.mainDocumentURL = index
        let (stream, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == current else { return [] }
        if [301, 302, 303, 307, 308].contains(http.statusCode) {
          guard let location = http.value(forHTTPHeaderField: "Location"),
            let next = URL(string: location, relativeTo: current)?.absoluteURL,
            indexRedirect(next, host: host)
          else { return [] }
          // Some URLSession implementations discard the public site's state on
          // a stopped redirect. Keep it only in this request's ephemeral store.
          if current.host == host, current.path == "/connect.php", next == index,
            let fields = http.allHeaderFields as? [String: String]
          {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: current)
            session.configuration.httpCookieStorage?.setCookies(
              cookies, for: current, mainDocumentURL: index)
          }
          current = next
          continue
        }
        guard http.statusCode == 200, current == index, http.mimeType == "text/html",
          http.expectedContentLength <= 1_000_000
        else { return [] }
        var data = Data()
        for try await byte in stream {
          guard data.count < 1_000_000 else { return [] }
          data.append(byte)
        }
        return publicGames(String(decoding: data, as: UTF8.self))
      }
    } catch { return [] }
    return []
  }
}
