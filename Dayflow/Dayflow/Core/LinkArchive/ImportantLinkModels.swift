import Foundation

struct ImportantLinkItem: Identifiable, Equatable, Sendable {
  let id: Int64
  let url: String
  let normalizedURL: String
  let title: String
  let field: String
  let tags: [String]
  let note: String
  let contentExcerpt: String
  let createdAt: Date
  let digestDay: String?

  init(
    id: Int64,
    url: String,
    normalizedURL: String,
    title: String,
    field: String = "",
    tags: [String] = [],
    note: String,
    contentExcerpt: String,
    createdAt: Date,
    digestDay: String?
  ) {
    self.id = id
    self.url = url
    self.normalizedURL = normalizedURL
    self.title = title
    self.field = field
    self.tags = tags
    self.note = note
    self.contentExcerpt = contentExcerpt
    self.createdAt = createdAt
    self.digestDay = digestDay
  }

  var displayTitle: String {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty { return trimmed }
    return URL(string: normalizedURL)?.host ?? normalizedURL
  }

  var host: String {
    URL(string: normalizedURL)?.host ?? normalizedURL
  }
}

struct ImportantLinkDigest: Equatable, Sendable {
  enum Status: String, Sendable {
    case success
    case failed
  }

  let day: String
  let status: Status
  let summaryMarkdown: String
  let linkCount: Int
  let errorMessage: String
  let updatedAt: Date
}

enum ImportantLinkURLNormalizer {
  static func normalize(_ rawValue: String) -> URL? {
    let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }

    let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
    guard var components = URLComponents(string: candidate),
      let scheme = components.scheme?.lowercased(),
      scheme == "http" || scheme == "https",
      let host = components.host?.lowercased(),
      !host.isEmpty
    else { return nil }

    components.scheme = scheme
    components.host = host
    components.fragment = nil
    if components.path == "/" { components.path = "" }
    return components.url
  }
}

enum ImportantLinkComposerParser {
  static func parse(_ text: String) -> (url: String, note: String)? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }

    let detector = try? NSDataDetector(
      types: NSTextCheckingResult.CheckingType.link.rawValue)
    let fullRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
    if let match = detector?.firstMatch(in: trimmed, options: [], range: fullRange),
      let detectedURL = match.url,
      let normalized = ImportantLinkURLNormalizer.normalize(detectedURL.absoluteString),
      let matchRange = Range(match.range, in: trimmed)
    {
      var note = trimmed
      note.removeSubrange(matchRange)
      note = note.trimmingCharacters(
        in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-—:：,，")))
      return (normalized.absoluteString, note)
    }

    guard let normalized = ImportantLinkURLNormalizer.normalize(trimmed) else { return nil }
    return (normalized.absoluteString, "")
  }
}

enum ImportantLinkDigestPromptBuilder {
  static func prompt(day: String, links: [ImportantLinkItem]) -> String {
    let payload = links.prefix(20).enumerated().map { index, link in
      let note = String(link.note.prefix(1_500))
      let excerpt = String(link.contentExcerpt.prefix(4_000))
      return """
      [\(index + 1)]
      Title: \(link.displayTitle)
      URL: \(link.normalizedURL)
      User note: \(note.isEmpty ? "(none)" : note)
      Page excerpt: \(excerpt.isEmpty ? "(unavailable)" : excerpt)
      """
    }.joined(separator: "\n\n")

    return """
      You are organizing the user's personally selected important reading links for \(day).
      Write in the same language used by the majority of the notes and excerpts.

      Requirements:
      - Use only the supplied evidence. Do not invent claims from a URL or title.
      - Group related links into 2-5 themes when possible.
      - Explain the concrete takeaway from each theme, not just a list of titles.
      - Point out useful connections, disagreements, or repeated ideas across links.
      - End with up to 3 specific follow-ups only when supported by the material.
      - Preserve every source as a Markdown link using its title and URL.
      - If page content is unavailable, say that only the title or user note was available.
      - Keep the result concise and useful for revisiting later.

      Output Markdown with these sections:
      # Important links for \(day)
      ## Themes
      ## Key takeaways
      ## Connections
      ## Follow-ups
      ## Sources

      MATERIALS
      \(payload)
      """
  }
}

enum ImportantLinkDigestSchedule {
  static func target(now: Date, calendar: Calendar = .current) -> (day: String, cutoff: Date) {
    let startOfToday = calendar.startOfDay(for: now)
    let hour = calendar.component(.hour, from: now)
    if hour >= 21 {
      return (dayString(for: now, calendar: calendar), now)
    }

    let yesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday
    return (dayString(for: yesterday, calendar: calendar), startOfToday)
  }

  static func dayString(for date: Date, calendar: Calendar = .current) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(
      format: "%04d-%02d-%02d",
      parts.year ?? 0,
      parts.month ?? 0,
      parts.day ?? 0)
  }
}
