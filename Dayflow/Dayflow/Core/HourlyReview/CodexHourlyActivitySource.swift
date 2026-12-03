import Foundation
import GRDB

enum CodexHourlyActivitySource {
  static func fetch(periodStart: Date, periodEnd: Date) -> [CodexHourlyActivity] {
    for databaseURL in databaseCandidates() {
      if let activities = try? fetch(
        from: databaseURL,
        periodStart: periodStart,
        periodEnd: periodEnd
      ) {
        return activities
      }
    }
    return []
  }

  private static func fetch(
    from databaseURL: URL,
    periodStart: Date,
    periodEnd: Date
  ) throws -> [CodexHourlyActivity] {
    // Keep enough context to summarize the latest active threads when the
    // current hour itself has not produced a thread-row update yet.
    let lookbackStart = periodStart.addingTimeInterval(-48 * 60 * 60)
    var configuration = Configuration()
    configuration.readonly = true
    configuration.prepareDatabase { db in
      try db.execute(sql: "PRAGMA busy_timeout = 1000")
    }
    let queue = try DatabaseQueue(path: databaseURL.path, configuration: configuration)

    return try queue.read { db in
      guard try db.tableExists("threads") else { return [] }
      let threadColumns = Set(try db.columns(in: "threads").map(\.name))
      guard threadColumns.contains("cwd"), threadColumns.contains("updated_at") else { return [] }

      let titleExpression = threadColumns.contains("title")
        ? "NULLIF(TRIM(t.title), '')"
        : "''"
      let firstMessageExpression = threadColumns.contains("first_user_message")
        ? "NULLIF(TRIM(t.first_user_message), '')"
        : "''"
      let previewExpression = threadColumns.contains("preview")
        ? "NULLIF(TRIM(t.preview), '')"
        : "''"
      let timestampExpression = threadColumns.contains("updated_at_ms")
        ? "CASE WHEN t.updated_at_ms > 0 THEN t.updated_at_ms / 1000.0 ELSE t.updated_at END"
        : "t.updated_at"

      let hasProjects = try db.tableExists("projects")
        && threadColumns.contains("project_id")
        && Set(try db.columns(in: "projects").map(\.name)).isSuperset(of: ["id", "name"])
      let projectExpression = hasProjects ? "COALESCE(NULLIF(TRIM(p.name), ''), '')" : "''"
      let projectJoin = hasProjects ? "LEFT JOIN projects p ON p.id = t.project_id" : ""
      let rolloutExpression = threadColumns.contains("rollout_path") ? "t.rollout_path" : "''"
      let rows = try Row.fetchAll(
        db,
        sql: """
          SELECT t.id AS thread_id,
                 \(titleExpression) AS activity_title,
                 \(firstMessageExpression) AS first_user_message,
                 \(previewExpression) AS thread_preview,
                 \(projectExpression) AS project_name,
                 t.cwd AS working_directory,
                 \(rolloutExpression) AS rollout_path,
                 \(timestampExpression) AS activity_timestamp
          FROM threads t
          \(projectJoin)
          WHERE \(timestampExpression) >= ?
            AND \(timestampExpression) < ?
          ORDER BY activity_timestamp DESC
          LIMIT 120
          """,
        arguments: [lookbackStart.timeIntervalSince1970, periodEnd.timeIntervalSince1970]
      )

      return rows.compactMap { row in
        let storedTitle: String = row["activity_title"] ?? ""
        let firstMessage: String = row["first_user_message"] ?? ""
        let preview: String = row["thread_preview"] ?? ""
        let workingDirectory: String = row["working_directory"] ?? ""
        let timestamp: Double = row["activity_timestamp"] ?? 0
        guard timestamp > 0 else { return nil }
        let storedProject: String = row["project_name"] ?? ""
        let fallbackProject = URL(fileURLWithPath: workingDirectory).lastPathComponent
        let rolloutPath: String = row["rollout_path"] ?? ""
        let recentUserText = latestUserText(
          rolloutPath: rolloutPath,
          periodStart: lookbackStart,
          periodEnd: periodEnd)
        let fallbackTitle = [storedTitle, firstMessage, preview]
          .map(cleanUserText)
          .first(where: { !$0.isEmpty }) ?? ""
        let title = recentUserText ?? fallbackTitle
        guard !title.isEmpty else { return nil }
        return CodexHourlyActivity(
          threadID: row["thread_id"] ?? "",
          title: recentUserText ?? title,
          project: storedProject.isEmpty ? fallbackProject : storedProject,
          workingDirectory: workingDirectory,
          updatedAt: Date(timeIntervalSince1970: timestamp)
        )
      }
    }
  }

  private static func databaseCandidates() -> [URL] {
    let codexDirectory = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent(".codex", isDirectory: true)
    let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
    let urls = (try? FileManager.default.contentsOfDirectory(
      at: codexDirectory,
      includingPropertiesForKeys: Array(keys),
      options: [.skipsHiddenFiles]
    )) ?? []

    return urls.filter { url in
      url.lastPathComponent.hasPrefix("state_") && url.pathExtension == "sqlite"
    }.sorted { lhs, rhs in
      let left = try? lhs.resourceValues(forKeys: keys).contentModificationDate
      let right = try? rhs.resourceValues(forKeys: keys).contentModificationDate
      return (left ?? .distantPast) > (right ?? .distantPast)
    }
  }

  private static func latestUserText(
    rolloutPath: String,
    periodStart: Date,
    periodEnd: Date
  ) -> String? {
    guard !rolloutPath.isEmpty else { return nil }
    let url = URL(fileURLWithPath: rolloutPath)
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }

    do {
      let size = try handle.seekToEnd()
      let byteCount: UInt64 = 512 * 1_024
      let offset = size > byteCount ? size - byteCount : 0
      try handle.seek(toOffset: offset)
      guard let data = try handle.readToEnd(), let text = String(data: data, encoding: .utf8) else {
        return nil
      }
      var lines = text.split(separator: "\n", omittingEmptySubsequences: true)
      if offset > 0, !lines.isEmpty { lines.removeFirst() }

      let formatter = ISO8601DateFormatter()
      formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      let decoder = JSONDecoder()
      var latest: (Date, String)?
      for line in lines {
        guard let event = try? decoder.decode(RolloutEvent.self, from: Data(line.utf8)),
          event.type == "response_item",
          event.payload.type == "message",
          event.payload.role == "user",
          let timestamp = formatter.date(from: event.timestamp),
          timestamp >= periodStart,
          timestamp < periodEnd
        else { continue }
        let value = event.payload.content?
          .filter { $0.type == "input_text" }
          .compactMap(\.text)
          .map(cleanUserText)
          .filter { !$0.isEmpty }
          .joined(separator: " ") ?? ""
        guard !value.isEmpty else { continue }
        if latest == nil || timestamp > latest!.0 { latest = (timestamp, value) }
      }
      return latest?.1
    } catch {
      return nil
    }
  }

  private static func cleanUserText(_ text: String) -> String {
    let requestMarker = "## My request:"
    let selected = text.range(of: requestMarker).map { String(text[$0.upperBound...]) } ?? text
    let cleaned = selected
      .replacingOccurrences(of: #"<image[^>]*>.*?</image>"#, with: " ", options: .regularExpression)
      .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return cleaned.hasPrefix("<image") ? "" : cleaned
  }

  private struct RolloutEvent: Decodable {
    let type: String
    let timestamp: String
    let payload: Payload

    struct Payload: Decodable {
      let type: String?
      let role: String?
      let content: [Content]?
    }

    struct Content: Decodable {
      let type: String
      let text: String?
    }
  }
}
