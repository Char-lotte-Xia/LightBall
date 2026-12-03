import Foundation
import GRDB

extension StorageManager {
  func saveFocusOrbEntry(
    kind: FocusOrbFunction,
    field: String,
    note: String,
    remindAt: Date? = nil
  ) -> FocusOrbEntry? {
    let now = Int(Date().timeIntervalSince1970)
    return try? timedWrite("saveFocusOrbEntry") { db in
      try db.execute(
        sql: """
              INSERT INTO focus_orb_entries(
                kind, field, note, status, remind_at, created_at, updated_at
              ) VALUES (?, ?, ?, 'queued', ?, ?, ?)
          """,
        arguments: [
          kind.rawValue,
          field.trimmingCharacters(in: .whitespacesAndNewlines),
          note.trimmingCharacters(in: .whitespacesAndNewlines),
          remindAt.map { Int($0.timeIntervalSince1970) },
          now,
          now,
        ])
      guard
        let row = try Row.fetchOne(
          db, sql: "SELECT * FROM focus_orb_entries WHERE id = ?", arguments: [db.lastInsertedRowID])
      else { return nil }
      return focusOrbEntry(from: row)
    }
  }

  func fetchFocusOrbEntries(kind: FocusOrbFunction, limit: Int = 50) -> [FocusOrbEntry] {
    (try? timedRead("fetchFocusOrbEntries") { db in
      let rows = try Row.fetchAll(
        db,
        sql: """
              SELECT * FROM focus_orb_entries
              WHERE kind = ?
              ORDER BY status ASC, COALESCE(remind_at, updated_at) ASC, id DESC
              LIMIT ?
          """,
        arguments: [kind.rawValue, max(1, limit)])
      return rows.map(focusOrbEntry(from:))
    }) ?? []
  }

  @discardableResult
  func setFocusOrbEntryDone(id: Int64, done: Bool) -> Bool {
    do {
      try timedWrite("setFocusOrbEntryDone") { db in
        try db.execute(
          sql: "UPDATE focus_orb_entries SET status = ?, updated_at = ? WHERE id = ?",
          arguments: [
            done ? FocusOrbEntry.Status.done.rawValue : FocusOrbEntry.Status.queued.rawValue,
            Int(Date().timeIntervalSince1970),
            id,
          ])
      }
      return true
    } catch {
      return false
    }
  }

  private func focusOrbEntry(from row: Row) -> FocusOrbEntry {
    let remindAt: Int? = row["remind_at"]
    let createdAt: Int = row["created_at"]
    let updatedAt: Int = row["updated_at"]
    let kindRaw: String = row["kind"] ?? FocusOrbFunction.idea.rawValue
    let statusRaw: String = row["status"] ?? FocusOrbEntry.Status.queued.rawValue
    return FocusOrbEntry(
      id: row["id"],
      kind: FocusOrbFunction(rawValue: kindRaw) ?? .idea,
      field: row["field"] ?? "",
      note: row["note"] ?? "",
      status: FocusOrbEntry.Status(rawValue: statusRaw) ?? .queued,
      remindAt: remindAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
      createdAt: Date(timeIntervalSince1970: TimeInterval(createdAt)),
      updatedAt: Date(timeIntervalSince1970: TimeInterval(updatedAt)))
  }
}
