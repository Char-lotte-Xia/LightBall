import Foundation
import GRDB

extension StorageManager {
  func prepareHourlyReview(periodEnd: Date, intervalMinutes: Int) -> HourlyReviewDraft? {
    let endTimestamp = Int(periodEnd.timeIntervalSince1970)
    let startTimestamp = endTimestamp - max(1, intervalMinutes) * 60
    let periodStart = Date(timeIntervalSince1970: TimeInterval(startTimestamp))
    let codexActivities = CodexHourlyActivitySource.fetch(
      periodStart: periodStart,
      periodEnd: periodEnd
    )

    return try? timedWrite("prepareHourlyReview") { db in
      let existing = try Row.fetchOne(
        db,
        sql: """
              SELECT * FROM hourly_reviews
              WHERE period_start_ts = ? AND period_end_ts = ?
              LIMIT 1
          """,
        arguments: [startTimestamp, endTimestamp]
      )
      if let existing {
        let statusRaw: String = existing["status"] ?? HourlyReviewStatus.pending.rawValue
        if statusRaw != HourlyReviewStatus.pending.rawValue {
          return hourlyReview(from: existing)
        }
      }

      let rows = try Row.fetchAll(
        db,
        sql: """
              SELECT id, start_ts, end_ts, title, summary, category, subcategory
              FROM timeline_cards
              WHERE is_deleted = 0
                AND start_ts IS NOT NULL
                AND end_ts IS NOT NULL
                AND end_ts > ?
                AND start_ts < ?
              ORDER BY start_ts ASC, id ASC
          """,
        arguments: [startTimestamp, endTimestamp]
      )
      let cards = rows.map { row in
        HourlyReviewSourceCard(
          id: row["id"],
          startTimestamp: row["start_ts"],
          endTimestamp: row["end_ts"],
          title: row["title"] ?? "",
          summary: row["summary"] ?? "",
          category: row["category"] ?? "",
          subcategory: row["subcategory"] ?? ""
        )
      }
      let timelineSuggestion = HourlyReviewSuggestionBuilder.build(
        cards: cards,
        periodStart: startTimestamp,
        periodEnd: endTimestamp
      )
      let suggestion: HourlyReviewSuggestion
      if let codexSuggestion = CodexHourlySuggestionBuilder.build(activities: codexActivities) {
        suggestion = HourlyReviewSuggestion(
          title: codexSuggestion.title,
          summary: codexSuggestion.summary,
          project: codexSuggestion.project,
          activityType: codexSuggestion.activityType,
          sourceCardIDs: timelineSuggestion.sourceCardIDs,
          confidence: max(codexSuggestion.confidence, timelineSuggestion.confidence)
        )
      } else {
        suggestion = timelineSuggestion
      }
      let sourceCardIDs = suggestion.sourceCardIDs.map(String.init).joined(separator: ",")
      let timestamp = Int(Date().timeIntervalSince1970)

      if let existing {
        let id: Int64 = existing["id"]
        try db.execute(
          sql: """
                UPDATE hourly_reviews
                SET suggested_title = ?, suggested_summary = ?, project = ?,
                    activity_type = ?, source_card_ids = ?, confidence = ?, updated_at = ?
                WHERE id = ?
            """,
          arguments: [
            suggestion.title,
            suggestion.summary,
            suggestion.project,
            suggestion.activityType.rawValue,
            sourceCardIDs,
            suggestion.confidence,
            timestamp,
            id,
          ])
        guard
          let refreshed = try Row.fetchOne(
            db, sql: "SELECT * FROM hourly_reviews WHERE id = ? LIMIT 1", arguments: [id])
        else { return nil }
        return hourlyReview(from: refreshed)
      }

      try db.execute(
        sql: """
              INSERT INTO hourly_reviews(
                period_start_ts, period_end_ts, status, suggested_title,
                suggested_summary, notes, project, activity_type,
                source_card_ids, confidence, created_at, updated_at
              ) VALUES (?, ?, 'pending', ?, ?, '', ?, ?, ?, ?, ?, ?)
          """,
        arguments: [
          startTimestamp,
          endTimestamp,
          suggestion.title,
          suggestion.summary,
          suggestion.project,
          suggestion.activityType.rawValue,
          sourceCardIDs,
          suggestion.confidence,
          timestamp,
          timestamp,
        ]
      )

      return HourlyReviewDraft(
        id: db.lastInsertedRowID,
        periodStart: Date(timeIntervalSince1970: TimeInterval(startTimestamp)),
        periodEnd: Date(timeIntervalSince1970: TimeInterval(endTimestamp)),
        status: .pending,
        suggestedTitle: suggestion.title,
        finalTitle: nil,
        suggestedSummary: suggestion.summary,
        finalSummary: nil,
        notes: "",
        project: suggestion.project,
        activityType: suggestion.activityType,
        sourceCardIDs: suggestion.sourceCardIDs,
        confidence: suggestion.confidence,
        isCompleted: true,
        carriedFromReviewIDs: []
      )
    }
  }

  func fetchHourlyReview(id: Int64) -> HourlyReviewDraft? {
    try? timedRead("fetchHourlyReview") { db in
      guard
        let row = try Row.fetchOne(
          db,
          sql: "SELECT * FROM hourly_reviews WHERE id = ? LIMIT 1",
          arguments: [id]
        )
      else { return nil }
      return hourlyReview(from: row)
    }
  }

  func fetchHourlyReviews(periodStart: Date, periodEnd: Date, limit: Int = 24)
    -> [HourlyReviewDraft]
  {
    let startTimestamp = Int(periodStart.timeIntervalSince1970)
    let endTimestamp = Int(periodEnd.timeIntervalSince1970)
    return
      (try? timedRead("fetchHourlyReviews") { db in
        let rows = try Row.fetchAll(
          db,
          sql: """
                SELECT * FROM hourly_reviews
                WHERE period_end_ts >= ? AND period_start_ts < ?
                ORDER BY period_end_ts DESC, id DESC
                LIMIT ?
            """,
          arguments: [startTimestamp, endTimestamp, max(1, limit)]
        )
        return rows.map(hourlyReview(from:))
      }) ?? []
  }

  func fetchUnfinishedHourlyReviews(before: Date, limit: Int = 6) -> [HourlyReviewDraft] {
    let timestamp = Int(before.timeIntervalSince1970)
    return
      (try? timedRead("fetchUnfinishedHourlyReviews") { db in
        let rows = try Row.fetchAll(
          db,
          sql: """
                SELECT * FROM hourly_reviews
                WHERE status = 'confirmed'
                  AND is_completed = 0
                  AND period_end_ts <= ?
                ORDER BY period_end_ts DESC, id DESC
                LIMIT ?
            """,
          arguments: [timestamp, max(1, limit)]
        )
        return rows.map(hourlyReview(from:))
      }) ?? []
  }

  @discardableResult
  func confirmHourlyReview(
    id: Int64,
    title: String,
    summary: String,
    notes: String,
    project: String,
    activityType: ResearchActivityType,
    isCompleted: Bool = true,
    carriedFromReviewIDs: [Int64] = []
  ) -> Bool {
    let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanTitle.isEmpty else { return false }
    do {
      try timedWrite("confirmHourlyReview") { db in
        try db.execute(
          sql: """
                UPDATE hourly_reviews
                SET status = 'confirmed', final_title = ?, final_summary = ?, notes = ?, project = ?,
                    activity_type = ?, is_completed = ?, carried_from_review_ids = ?, updated_at = ?
                WHERE id = ?
            """,
          arguments: [
            cleanTitle,
            summary.trimmingCharacters(in: .whitespacesAndNewlines),
            notes.trimmingCharacters(in: .whitespacesAndNewlines),
            project.trimmingCharacters(in: .whitespacesAndNewlines),
            activityType.rawValue,
            isCompleted ? 1 : 0,
            carriedFromReviewIDs.map(String.init).joined(separator: ","),
            Int(Date().timeIntervalSince1970),
            id,
          ]
        )
        for carriedID in Set(carriedFromReviewIDs) where carriedID != id {
          try db.execute(
            sql: "UPDATE hourly_reviews SET is_completed = 1, updated_at = ? WHERE id = ?",
            arguments: [Int(Date().timeIntervalSince1970), carriedID]
          )
        }
      }
      return true
    } catch {
      print("[HourlyReview] Failed to confirm review \(id): \(error)")
      return false
    }
  }

  @discardableResult
  func skipHourlyReview(id: Int64) -> Bool {
    do {
      try timedWrite("skipHourlyReview") { db in
        try db.execute(
          sql: """
                UPDATE hourly_reviews
                SET status = 'skipped', updated_at = ?
                WHERE id = ?
            """,
          arguments: [Int(Date().timeIntervalSince1970), id]
        )
      }
      return true
    } catch {
      print("[HourlyReview] Failed to skip review \(id): \(error)")
      return false
    }
  }

  private func hourlyReview(from row: Row) -> HourlyReviewDraft {
    let sourceCardIDsString: String = row["source_card_ids"] ?? ""
    let sourceCardIDs =
      sourceCardIDsString
      .split(separator: ",")
      .compactMap { Int64($0) }
    let carriedFromReviewIDsString: String = row["carried_from_review_ids"] ?? ""
    let carriedFromReviewIDs =
      carriedFromReviewIDsString
      .split(separator: ",")
      .compactMap { Int64($0) }
    let statusRaw: String = row["status"] ?? HourlyReviewStatus.pending.rawValue
    let activityTypeRaw: String = row["activity_type"] ?? ResearchActivityType.other.rawValue
    let startTimestamp: Int = row["period_start_ts"]
    let endTimestamp: Int = row["period_end_ts"]
    let isCompletedValue: Int = row["is_completed"] ?? 1

    return HourlyReviewDraft(
      id: row["id"],
      periodStart: Date(timeIntervalSince1970: TimeInterval(startTimestamp)),
      periodEnd: Date(timeIntervalSince1970: TimeInterval(endTimestamp)),
      status: HourlyReviewStatus(rawValue: statusRaw) ?? .pending,
      suggestedTitle: row["suggested_title"] ?? "",
      finalTitle: row["final_title"],
      suggestedSummary: row["suggested_summary"] ?? "",
      finalSummary: row["final_summary"],
      notes: row["notes"] ?? "",
      project: row["project"] ?? "",
      activityType: ResearchActivityType(rawValue: activityTypeRaw) ?? .other,
      sourceCardIDs: sourceCardIDs,
      confidence: row["confidence"] ?? 0,
      isCompleted: isCompletedValue != 0,
      carriedFromReviewIDs: carriedFromReviewIDs
    )
  }
}
