import Foundation
import NaturalLanguage

enum HourlyReviewStatus: String, Codable, Equatable, Sendable {
  case pending
  case confirmed
  case skipped
}

enum ResearchActivityType: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
  case research
  case coding
  case experiment
  case meeting
  case writing
  case admin
  case breakTime = "break"
  case other

  var id: String { rawValue }

  var title: String {
    switch self {
    case .research: return String(localized: "Research")
    case .coding: return String(localized: "Coding")
    case .experiment: return String(localized: "Experiment")
    case .meeting: return String(localized: "Meeting")
    case .writing: return String(localized: "Writing")
    case .admin: return String(localized: "Admin")
    case .breakTime: return String(localized: "Break")
    case .other: return String(localized: "Other")
    }
  }
}

struct HourlyReviewDraft: Identifiable, Sendable {
  let id: Int64
  let periodStart: Date
  let periodEnd: Date
  let status: HourlyReviewStatus
  let suggestedTitle: String
  let finalTitle: String?
  let suggestedSummary: String
  let finalSummary: String?
  let notes: String
  let project: String
  let activityType: ResearchActivityType
  let sourceCardIDs: [Int64]
  let confidence: Double
  let isCompleted: Bool
  let carriedFromReviewIDs: [Int64]

  var displayTitle: String {
    let final = finalTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return final.isEmpty ? suggestedTitle : final
  }

  var displaySummary: String {
    let final = finalSummary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return final.isEmpty ? suggestedSummary : final
  }

  var displayTags: [String] {
    HourlyReviewTagBuilder.tags(project: project, activityType: activityType)
  }
}

struct HourlyReviewSourceCard: Sendable {
  let id: Int64
  let startTimestamp: Int
  let endTimestamp: Int
  let title: String
  let summary: String
  let category: String
  let subcategory: String
}

struct HourlyReviewSuggestion: Sendable {
  let title: String
  let summary: String
  let project: String
  let activityType: ResearchActivityType
  let sourceCardIDs: [Int64]
  let confidence: Double
}

struct CodexHourlyActivity: Sendable {
  let threadID: String
  let title: String
  let project: String
  let workingDirectory: String
  let updatedAt: Date
}

struct DailyTaskTimeSegment: Identifiable, Sendable {
  let id: String
  let start: Date
  let end: Date
}

struct DailyTaskTimeSummary: Identifiable, Sendable {
  let id: String
  let title: String
  let project: String
  let totalSeconds: TimeInterval
  let segments: [DailyTaskTimeSegment]
}

enum DailyTaskTimeSummaryBuilder {
  static func build(
    reviews: [HourlyReviewDraft],
    dayStart: Date,
    dayEnd: Date
  ) -> [DailyTaskTimeSummary] {
    struct Group {
      var title: String
      var project: String
      var intervals: [(Date, Date)]
    }

    var groups: [String: Group] = [:]
    for review in reviews where review.status == .confirmed {
      let start = max(review.periodStart, dayStart)
      let end = min(review.periodEnd, dayEnd)
      guard end > start else { continue }
      let project = review.project.trimmingCharacters(in: .whitespacesAndNewlines)
      let title = HourlyReviewTextLimiter.limit(review.displayTitle, maxWords: 10)
      let key = project.isEmpty ? title.lowercased() : project.lowercased()
      guard !key.isEmpty else { continue }
      var group = groups[key] ?? Group(title: title, project: project, intervals: [])
      group.intervals.append((start, end))
      groups[key] = group
    }

    return groups.map { key, group in
      let merged = merge(group.intervals)
      let segments = merged.enumerated().map { index, interval in
        DailyTaskTimeSegment(
          id: "\(key)-\(index)-\(interval.0.timeIntervalSince1970)",
          start: interval.0,
          end: interval.1)
      }
      return DailyTaskTimeSummary(
        id: key,
        title: group.title,
        project: group.project,
        totalSeconds: merged.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) },
        segments: segments)
    }
    .sorted {
      if $0.totalSeconds != $1.totalSeconds { return $0.totalSeconds > $1.totalSeconds }
      return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
    }
  }

  private static func merge(_ intervals: [(Date, Date)]) -> [(Date, Date)] {
    let sorted = intervals.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }
    guard var current = sorted.first else { return [] }
    var result: [(Date, Date)] = []
    for interval in sorted.dropFirst() {
      if interval.0 <= current.1 {
        current.1 = max(current.1, interval.1)
      } else {
        result.append(current)
        current = interval
      }
    }
    result.append(current)
    return result
  }
}

enum CodexHourlySuggestionBuilder {
  static func build(activities: [CodexHourlyActivity]) -> HourlyReviewSuggestion? {
    let ranked = activities
      .filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
      .sorted { $0.updatedAt > $1.updatedAt }
    guard !ranked.isEmpty else { return nil }

    let useful = ranked.filter { !isGeneric($0.title) }
    let primary = useful.first ?? ranked[0]
    // The newest meaningful thread is the best project anchor. Counting all
    // rows would let a busy workspace with many old threads drown out the
    // topic that was actually active most recently.
    let project = primary.project
    let combined = ranked.prefix(8).map { "\($0.title) \($0.project) \($0.workingDirectory)" }
      .joined(separator: " ")
    let activityType = HourlyReviewSuggestionBuilder.inferActivityType(from: combined)
    let shortTitle = HourlyReviewTextLimiter.limit(primary.title, maxWords: 10)
    let detail = uniqueTitles(ranked).prefix(2).map {
      HourlyReviewTextLimiter.limit($0, maxWords: 10)
    }.joined(separator: " · ")

    return HourlyReviewSuggestion(
      title: shortTitle.isEmpty ? String(localized: "Codex activity") : shortTitle,
      summary: detail,
      project: project,
      activityType: activityType,
      sourceCardIDs: [],
      confidence: min(1, 0.62 + Double(min(4, ranked.count)) * 0.08)
    )
  }

  private static let genericTitles: Set<String> = [
    "guardian review", "code review", "new task", "untitled",
  ]

  private static func isGeneric(_ title: String) -> Bool {
    let normalized = title
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    return genericTitles.contains(normalized)
      || normalized.contains("approval review")
      || normalized == "guardian"
  }

  private static func uniqueTitles(_ activities: [CodexHourlyActivity]) -> [String] {
    var seen = Set<String>()
    return activities.compactMap { activity in
      let title = activity.title.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !title.isEmpty, seen.insert(title).inserted else { return nil }
      return title
    }
  }
}

enum HourlyReviewTextLimiter {
  static func limit(_ text: String, maxWords: Int) -> String {
    let normalized = text
      .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalized.isEmpty, maxWords > 0 else { return "" }

    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.string = normalized
    var ranges: [Range<String.Index>] = []
    tokenizer.enumerateTokens(in: normalized.startIndex..<normalized.endIndex) { range, _ in
      ranges.append(range)
      return ranges.count < maxWords
    }
    guard let last = ranges.last else { return normalized }
    return String(normalized[..<last.upperBound])
      .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
  }
}

enum HourlyReviewTagBuilder {
  static func tags(project: String, activityType: ResearchActivityType) -> [String] {
    var values: [String] = []
    let projectTag = normalized(project)
    if !projectTag.isEmpty { values.append("#\(projectTag)") }
    values.append("#\(activityType.rawValue)")
    return values
  }

  private static func normalized(_ value: String) -> String {
    let cleaned = value
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
      .replacingOccurrences(of: " ", with: "-")
      .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    return String(cleaned.prefix(28)).trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
  }
}

enum HourlyReviewSuggestionBuilder {
  static func build(
    cards: [HourlyReviewSourceCard],
    periodStart: Int,
    periodEnd: Int
  ) -> HourlyReviewSuggestion {
    let validCards = cards.filter {
      $0.endTimestamp > periodStart && $0.startTimestamp < periodEnd
    }

    guard !validCards.isEmpty else {
      return HourlyReviewSuggestion(
        title: String(localized: "Uncategorized activity"),
        summary: String(localized: "No timeline activity was captured for this period."),
        project: "",
        activityType: .other,
        sourceCardIDs: [],
        confidence: 0
      )
    }

    let titleWeights = weightedValues(
      cards: validCards,
      periodStart: periodStart,
      periodEnd: periodEnd,
      value: { $0.title }
    )
    let projectWeights = weightedValues(
      cards: validCards,
      periodStart: periodStart,
      periodEnd: periodEnd,
      value: { $0.category }
    )

    let totalTitleSeconds = titleWeights.reduce(0) { $0 + $1.seconds }
    let dominantTitle = titleWeights.first
    let dominantShare =
      dominantTitle.map {
        Double($0.seconds) / Double(max(1, totalTitleSeconds))
      } ?? 0
    let focusedCards =
      dominantShare >= 0.6
      ? validCards.filter { $0.title == dominantTitle?.value }
      : validCards
    let rawTitle = titleWeights.prefix(dominantShare >= 0.6 ? 1 : 2)
      .map(\.value)
      .joined(separator: " / ")
    let title = HourlyReviewTextLimiter.limit(rawTitle, maxWords: 10)
    let rankedCards = focusedCards.sorted {
      overlapDuration($0, periodStart: periodStart, periodEnd: periodEnd)
        > overlapDuration($1, periodStart: periodStart, periodEnd: periodEnd)
    }
    let summaries = uniqueNonEmpty(rankedCards.map(\.summary)).prefix(2)
    let summary =
      summaries.isEmpty
      ? uniqueNonEmpty(rankedCards.map(\.subcategory)).prefix(2).joined(separator: " | ")
      : summaries.joined(separator: " | ")
    let combinedText = focusedCards.map {
      "\($0.title) \($0.summary) \($0.category) \($0.subcategory)"
    }.joined(separator: " ")

    let coveredSeconds = mergedCoverage(
      cards: validCards,
      periodStart: periodStart,
      periodEnd: periodEnd
    )
    let periodSeconds = max(1, periodEnd - periodStart)

    return HourlyReviewSuggestion(
      title: title.isEmpty ? String(localized: "Recent activity") : title,
      summary: summary,
      project: projectWeights.first?.value ?? "",
      activityType: inferActivityType(from: combinedText),
      sourceCardIDs: validCards.map(\.id),
      confidence: min(1, Double(coveredSeconds) / Double(periodSeconds))
    )
  }

  static func inferActivityType(from text: String) -> ResearchActivityType {
    let value = text.lowercased()
    let rules: [(ResearchActivityType, [String])] = [
      (.meeting, ["meeting", "zoom", "teams", "calendar", "会议", "讨论"]),
      (
        .experiment,
        ["experiment", "training", "train", "eval", "checkpoint", "wandb", "实验", "训练", "评测"]
      ),
      (.coding, ["code", "coding", "debug", "vscode", "cursor", "codex", "代码", "编码", "调试"]),
      (.writing, ["writing", "draft", "latex", "overleaf", "document", "写作", "草稿", "文档"]),
      (.research, ["paper", "arxiv", "literature", "research", "论文", "文献", "阅读", "研究"]),
      (.admin, ["email", "inbox", "expense", "admin", "邮件", "报销", "行政"]),
      (.breakTime, ["break", "lunch", "idle", "休息", "午饭", "离开电脑"]),
    ]

    for (activityType, keywords) in rules where keywords.contains(where: value.contains) {
      return activityType
    }
    return .other
  }

  private struct WeightedValue {
    let value: String
    let seconds: Int
    let firstIndex: Int
  }

  private static func weightedValues(
    cards: [HourlyReviewSourceCard],
    periodStart: Int,
    periodEnd: Int,
    value: (HourlyReviewSourceCard) -> String
  ) -> [WeightedValue] {
    var totals: [String: (seconds: Int, firstIndex: Int)] = [:]
    for (index, card) in cards.enumerated() {
      let trimmed = value(card).trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { continue }
      let duration = max(
        0,
        min(periodEnd, card.endTimestamp) - max(periodStart, card.startTimestamp)
      )
      let current = totals[trimmed] ?? (0, index)
      totals[trimmed] = (current.seconds + duration, current.firstIndex)
    }
    return totals.map {
      WeightedValue(value: $0.key, seconds: $0.value.seconds, firstIndex: $0.value.firstIndex)
    }
    .sorted {
      if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
      return $0.firstIndex < $1.firstIndex
    }
  }

  private static func overlapDuration(
    _ card: HourlyReviewSourceCard,
    periodStart: Int,
    periodEnd: Int
  ) -> Int {
    max(0, min(periodEnd, card.endTimestamp) - max(periodStart, card.startTimestamp))
  }

  private static func mergedCoverage(
    cards: [HourlyReviewSourceCard],
    periodStart: Int,
    periodEnd: Int
  ) -> Int {
    let intervals = cards.compactMap { card -> (Int, Int)? in
      let start = max(periodStart, card.startTimestamp)
      let end = min(periodEnd, card.endTimestamp)
      return end > start ? (start, end) : nil
    }.sorted { lhs, rhs in
      lhs.0 == rhs.0 ? lhs.1 < rhs.1 : lhs.0 < rhs.0
    }

    guard var current = intervals.first else { return 0 }
    var total = 0
    for interval in intervals.dropFirst() {
      if interval.0 <= current.1 {
        current.1 = max(current.1, interval.1)
      } else {
        total += current.1 - current.0
        current = interval
      }
    }
    return total + current.1 - current.0
  }

  private static func uniqueNonEmpty(_ values: [String]) -> [String] {
    var seen = Set<String>()
    return values.compactMap { value in
      let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return nil }
      return trimmed
    }
  }
}
