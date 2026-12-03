import AppKit
import Foundation

struct ImportantLinkFetchedContent: Sendable {
  let title: String
  let excerpt: String
}

enum ImportantLinkContentFetcher {
  private static let maximumResponseBytes = 2_000_000
  private static let maximumExcerptCharacters = 6_000

  static func fetch(from url: URL) async -> ImportantLinkFetchedContent {
    var request = URLRequest(url: url)
    request.timeoutInterval = 15
    request.setValue(
      "Mozilla/5.0 (Macintosh; Intel Mac OS X) AppleWebKit/605.1.15 Dayflow/1.0",
      forHTTPHeaderField: "User-Agent")

    do {
      let (data, response) = try await URLSession.shared.data(for: request)
      guard let http = response as? HTTPURLResponse,
        (200..<400).contains(http.statusCode),
        data.count <= maximumResponseBytes
      else { return fallback(for: url) }

      let mimeType = http.mimeType?.lowercased() ?? ""
      guard mimeType.contains("html") || mimeType.contains("text") else {
        return fallback(for: url)
      }

      let title = extractTitle(from: data) ?? url.host ?? url.absoluteString
      let text = extractReadableText(from: data)
      return ImportantLinkFetchedContent(
        title: title,
        excerpt: String(text.prefix(maximumExcerptCharacters)))
    } catch {
      return fallback(for: url)
    }
  }

  private static func extractReadableText(from data: Data) -> String {
    guard
      let attributed = try? NSAttributedString(
        data: data,
        options: [
          .documentType: NSAttributedString.DocumentType.html,
          .characterEncoding: String.Encoding.utf8.rawValue,
        ],
        documentAttributes: nil)
    else { return "" }

    return attributed.string
      .components(separatedBy: .whitespacesAndNewlines)
      .filter { !$0.isEmpty }
      .joined(separator: " ")
  }

  private static func extractTitle(from data: Data) -> String? {
    guard let html = String(data: data, encoding: .utf8),
      let range = html.range(
        of: #"<title[^>]*>(.*?)</title>"#,
        options: [.regularExpression, .caseInsensitive])
    else { return nil }

    let rawTitle = String(html[range])
      .replacingOccurrences(of: #"<title[^>]*>"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: "</title>", with: "", options: .caseInsensitive)
    guard let data = rawTitle.data(using: .utf8) else { return rawTitle }
    return extractReadableText(from: data).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func fallback(for url: URL) -> ImportantLinkFetchedContent {
    ImportantLinkFetchedContent(title: url.host ?? url.absoluteString, excerpt: "")
  }
}
