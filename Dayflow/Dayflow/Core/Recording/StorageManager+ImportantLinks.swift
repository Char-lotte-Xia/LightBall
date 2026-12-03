import Foundation
import GRDB

extension StorageManager {
  func upsertImportantLink(
    url: URL,
    title: String,
    field: String = "",
    tags: [String] = [],
    note: String,
    contentExcerpt: String
  ) -> ImportantLinkItem? {
    let normalizedURL = url.absoluteString
    let timestamp = Int(Date().timeIntervalSince1970)

    return try? timedWrite("upsertImportantLink") { db in
      try db.execute(
        sql: """
              INSERT INTO important_links(
                url, normalized_url, title, field, tags, note, content_excerpt,
                created_at, updated_at, digest_day
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
              ON CONFLICT(normalized_url) DO UPDATE SET
                url = excluded.url,
                title = CASE WHEN excluded.title <> '' THEN excluded.title ELSE important_links.title END,
                field = CASE WHEN excluded.field <> '' THEN excluded.field ELSE important_links.field END,
                tags = CASE WHEN excluded.tags <> '' THEN excluded.tags ELSE important_links.tags END,
                note = CASE WHEN excluded.note <> '' THEN excluded.note ELSE important_links.note END,
                content_excerpt = CASE
                  WHEN excluded.content_excerpt <> '' THEN excluded.content_excerpt
                  ELSE important_links.content_excerpt
                END,
                updated_at = excluded.updated_at,
                digest_day = NULL
          """,
        arguments: [
          normalizedURL,
          normalizedURL,
          title.trimmingCharacters(in: .whitespacesAndNewlines),
          field.trimmingCharacters(in: .whitespacesAndNewlines),
          tags.joined(separator: ","),
          note.trimmingCharacters(in: .whitespacesAndNewlines),
          String(contentExcerpt.prefix(6_000)),
          timestamp,
          timestamp,
        ])

      guard
        let row = try Row.fetchOne(
          db,
          sql: "SELECT * FROM important_links WHERE normalized_url = ? LIMIT 1",
          arguments: [normalizedURL])
      else { return nil }
      return importantLink(from: row)
    }
  }

  func fetchImportantLinks(limit: Int = 30) -> [ImportantLinkItem] {
    (try? timedRead("fetchImportantLinks") { db in
      let rows = try Row.fetchAll(
        db,
        sql: """
              SELECT * FROM important_links
              ORDER BY updated_at DESC, id DESC
              LIMIT ?
          """,
        arguments: [max(1, limit)])
      return rows.map(importantLink(from:))
    }) ?? []
  }

  func fetchUndigestedImportantLinks(before cutoff: Date? = nil, limit: Int = 20)
    -> [ImportantLinkItem]
  {
    (try? timedRead("fetchUndigestedImportantLinks") { db in
      let rows: [Row]
      if let cutoff {
        rows = try Row.fetchAll(
          db,
          sql: """
                SELECT * FROM important_links
                WHERE digest_day IS NULL AND created_at < ?
                ORDER BY created_at ASC, id ASC
                LIMIT ?
            """,
          arguments: [Int(cutoff.timeIntervalSince1970), max(1, limit)])
      } else {
        rows = try Row.fetchAll(
          db,
          sql: """
                SELECT * FROM important_links
                WHERE digest_day IS NULL
                ORDER BY created_at ASC, id ASC
                LIMIT ?
            """,
          arguments: [max(1, limit)])
      }
      return rows.map(importantLink(from:))
    }) ?? []
  }

  func fetchImportantLinkDigest(forDay day: String) -> ImportantLinkDigest? {
    try? timedRead("fetchImportantLinkDigest") { db in
      guard
        let row = try Row.fetchOne(
          db,
          sql: "SELECT * FROM important_link_digests WHERE day = ? LIMIT 1",
          arguments: [day])
      else { return nil }
      return importantLinkDigest(from: row)
    }
  }

  func fetchLatestImportantLinkDigest() -> ImportantLinkDigest? {
    try? timedRead("fetchLatestImportantLinkDigest") { db in
      guard
        let row = try Row.fetchOne(
          db,
          sql: """
                SELECT * FROM important_link_digests
                WHERE status = 'success'
                ORDER BY updated_at DESC
                LIMIT 1
            """)
      else { return nil }
      return importantLinkDigest(from: row)
    }
  }

  func saveImportantLinkDigest(day: String, summary: String, linkIDs: [Int64]) throws {
    let timestamp = Int(Date().timeIntervalSince1970)
    try timedWrite("saveImportantLinkDigest") { db in
      try db.inTransaction {
        try db.execute(
          sql: """
                INSERT INTO important_link_digests(
                  day, status, summary_markdown, link_count, error_message,
                  created_at, updated_at
                ) VALUES (?, 'success', ?, ?, '', ?, ?)
                ON CONFLICT(day) DO UPDATE SET
                  status = 'success',
                  summary_markdown = excluded.summary_markdown,
                  link_count = excluded.link_count,
                  error_message = '',
                  updated_at = excluded.updated_at
            """,
          arguments: [day, summary, linkIDs.count, timestamp, timestamp])

        for id in linkIDs {
          try db.execute(
            sql: "UPDATE important_links SET digest_day = ?, updated_at = ? WHERE id = ?",
            arguments: [day, timestamp, id])
        }
        return .commit
      }
    }
  }

  func saveImportantLinkDigestFailure(day: String, error: String, linkCount: Int) {
    let timestamp = Int(Date().timeIntervalSince1970)
    try? timedWrite("saveImportantLinkDigestFailure") { db in
      try db.execute(
        sql: """
              INSERT INTO important_link_digests(
                day, status, summary_markdown, link_count, error_message,
                created_at, updated_at
              ) VALUES (?, 'failed', '', ?, ?, ?, ?)
              ON CONFLICT(day) DO UPDATE SET
                status = 'failed',
                link_count = excluded.link_count,
                error_message = excluded.error_message,
                updated_at = excluded.updated_at
          """,
        arguments: [day, linkCount, String(error.prefix(1_000)), timestamp, timestamp])
    }
  }

  private func importantLink(from row: Row) -> ImportantLinkItem {
    let createdAt: Int = row["created_at"]
    let tagsValue: String = row["tags"] ?? ""
    return ImportantLinkItem(
      id: row["id"],
      url: row["url"] ?? "",
      normalizedURL: row["normalized_url"] ?? "",
      title: row["title"] ?? "",
      field: row["field"] ?? "",
      tags: tagsValue.split(separator: ",").map(String.init),
      note: row["note"] ?? "",
      contentExcerpt: row["content_excerpt"] ?? "",
      createdAt: Date(timeIntervalSince1970: TimeInterval(createdAt)),
      digestDay: row["digest_day"])
  }

  private func importantLinkDigest(from row: Row) -> ImportantLinkDigest {
    let updatedAt: Int = row["updated_at"]
    let rawStatus: String = row["status"] ?? ImportantLinkDigest.Status.failed.rawValue
    return ImportantLinkDigest(
      day: row["day"] ?? "",
      status: ImportantLinkDigest.Status(rawValue: rawStatus) ?? .failed,
      summaryMarkdown: row["summary_markdown"] ?? "",
      linkCount: row["link_count"] ?? 0,
      errorMessage: row["error_message"] ?? "",
      updatedAt: Date(timeIntervalSince1970: TimeInterval(updatedAt)))
  }
}
