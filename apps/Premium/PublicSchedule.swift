import Foundation

// Independent of WebKit. This disposable session never gets the device login.
private final class ScheduleRedirect: NSObject, URLSessionTaskDelegate {
  let host: String
  init(host: String) { self.host = host }
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    guard let target = request.url, request.httpMethod == "GET",
      StreamEast.indexRedirect(target, host: host)
    else { return completionHandler(nil) }
    completionHandler(request)
  }
}

extension StreamEast {
  static func publicSchedule(host: String) async -> [Listing] {
    guard hosts.contains(host) else { return [] }
    let index = home(host)
    let config = URLSessionConfiguration.ephemeral
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForResource = 8
    let session = URLSession(
      configuration: config, delegate: ScheduleRedirect(host: host), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    do {
      let (stream, response) = try await session.bytes(from: index)
      guard let http = response as? HTTPURLResponse, http.statusCode == 200,
        http.url == index, http.mimeType == "text/html", http.expectedContentLength <= 1_000_000
      else { return [] }
      var data = Data()
      for try await byte in stream {
        guard data.count < 1_000_000 else { return [] }
        data.append(byte)
      }
      return publicGames(String(decoding: data, as: UTF8.self))
    } catch { return [] }
  }
}
