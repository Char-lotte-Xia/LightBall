import Foundation

struct HourlyTaskIdentity: Codable, Equatable, Sendable {
  let id: String
  let tag: String
  var hue: Double {
    let known: [String: Double] = ["dayflow": 0.58, "i2rt": 0.77, "robotwin": 0.11,
      "recovery": 0.34, "antigravity": 0.04, "handoff": 0.91, "canonical": 0.49]
    if let hue = known[id] { return hue }
    // Swift's Hasher is randomized on launch; use a stable hash for tag colors.
    let hash = id.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
    return Double(hash % 360) / 360
  }
}

struct HourlyTaskProgress: Codable, Identifiable, Equatable, Sendable {
  var id: String { task.id }
  let task: HourlyTaskIdentity
  var progress: String
  var evidenceAt: Date
  var threadIDs: [String]
  var edited = false
  var evidenceKind: String
}

struct HourlyTaskSnapshot: Codable, Identifiable, Sendable {
  var id: Date { start }
  let start: Date
  var rows: [HourlyTaskProgress]
  var confirmed = false
}

struct HourlyTaskArchive: Codable, Sendable {
  var version = 1
  var identities: [String: HourlyTaskIdentity] = [:]
  var hours: [HourlyTaskSnapshot] = []

  mutating func merge(_ incoming: [HourlyTaskSnapshot]) {
    for snapshot in incoming {
      if let index = hours.firstIndex(where: { $0.start == snapshot.start }) {
        // User edits survive refreshes; new tasks can still enter the same hour.
        let edits = hours[index].rows.filter(\.edited)
        var rows = snapshot.rows.filter { row in !edits.contains { $0.id == row.id } }
        rows += edits
        hours[index].rows = rows.sorted { $0.task.tag < $1.task.tag }
      } else { hours.append(snapshot) }
    }
    hours.sort { $0.start < $1.start }
  }

  static func load(from url: URL) throws -> Self {
    guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
    let value = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    guard value.version == 1 else { throw CocoaError(.fileReadUnknown) }
    return value
  }

  func save(to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(self).write(to: url, options: .atomic)
  }
}

enum HourlyTaskRules {
  // The task groups reviewed in the November 18 preview. New forks inherit these IDs.
  static let seeds: [String: HourlyTaskIdentity] = {
    let groups: [(String, String, [String])] = [
      ("i2rt", "i2rt", ["01a17186", "01a1e7a6", "01a1f1c3", "01a1f2a8"]),
      ("dayflow", "Dayflow", ["01a1ee07", "01a1f260"]),
      ("robotwin", "RoboTwin", ["01a1ee8b", "01a1f2a2"]),
      ("recovery", "Recovery", ["01a1eee9"]),
      ("antigravity", "Antigravity", ["01a1ee6b"]),
      ("handoff", "交接", ["01a1f210"]),
      ("canonical", "Canonical", ["01a1f26a"]),
    ]
    var result: [String: HourlyTaskIdentity] = [:]
    for (id, tag, prefixes) in groups {
      for prefix in prefixes { result[prefix] = HourlyTaskIdentity(id: id, tag: tag) }
    }
    return result
  }()

  static func identity(thread: String, parents: [String: String], titles: [String: String],
    saved: [String: HourlyTaskIdentity]) -> HourlyTaskIdentity {
    var current = thread
    var visited = Set<String>()
    while visited.insert(current).inserted {
      if let value = saved[current] { return value }
      if let value = seeds[String(current.prefix(8))] { return value }
      guard let parent = parents[current] else { break }
      current = parent
    }
    let title = sentence(titles[current] ?? titles[thread] ?? "")
    let tag = title.isEmpty ? "任务-\(current.prefix(6))" : tagLabel(title)
    return HourlyTaskIdentity(id: current, tag: tag)
  }

  static func tagLabel(_ title: String) -> String {
    if let titleTag = titleTag(title) { return titleTag }
    let names = ["FastWAM", "SWAM", "Dayflow", "Antigravity", "RoboTwin", "DreamZero", "Gemini", "i2rt", "Linux"]
    if let name = names.first(where: { title.localizedCaseInsensitiveContains($0) }) { return name }
    if title.contains("FK"), title.contains("转换") { return "EEF 转换" }
    let clean = title.replacingOccurrences(of: #"^(请|帮我|告诉我|看一下|检查一下|我想|我需要|一下|现在|之前|的|\s)+"#,
      with: "", options: .regularExpression)
    return String((clean.isEmpty ? title : clean).prefix(12))
  }

  static func titleTag(_ title: String) -> String? {
    guard let open = title.firstIndex(of: "【"),
      let close = title[title.index(after: open)...].firstIndex(of: "】") else { return nil }
    let value = title[title.index(after: open)..<close]
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    return value.isEmpty ? nil : String(value.prefix(24))
  }

  static func summary(request: String?, result: String?) -> String {
    let request = request?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let result = result?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    switch (request.isEmpty, result.isEmpty) {
    case (false, false): return "提问：\(request)；进展：\(result)"
    case (false, true): return "提问：\(request)"
    case (true, false): return result
    case (true, true): return ""
    }
  }

  static func sentence(_ raw: String) -> String {
    var text = raw
    if let marker = text.range(of: "## My request:") { text = String(text[marker.upperBound...]) }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !["# AGENTS.md", "<", "The following is the Codex agent history"].contains(where: trimmed.hasPrefix) else { return "" }
    text = text.replacingOccurrences(of: #"(?s)```.*?```"#, with: " ", options: .regularExpression)
      .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
      .replacingOccurrences(of: #"https?://\S+"#, with: "链接", options: .regularExpression)
    for rawLine in text.components(separatedBy: .newlines) {
      let line = rawLine.replacingOccurrences(of: #"^[\s#*>\-\d.、]+"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard line.count >= 6,
        !line.hasSuffix(":"), !line.hasSuffix("："),
        !["之前", "此前", "昨天", "上周", "历史", "我会", "接下来", "准备", "I will", "Next,"].contains(where: line.hasPrefix)
      else { continue }
      let first = line.components(separatedBy: CharacterSet(charactersIn: "。！？\n")).first ?? line
      if let colon = first.firstIndex(of: "："), first.distance(from: first.startIndex, to: colon) >= 6 {
        let lead = String(first[..<colon])
        if ["通过", "完成", "修复", "失败", "阻塞", "定位"].contains(where: lead.contains) { return String(lead.prefix(50)) }
      }
      return first.count > 50 ? String(first.prefix(49)) + "…" : first
    }
    return ""
  }
}

struct HourlyTaskScan: Sendable {
  let snapshots: [HourlyTaskSnapshot]
  let identities: [String: HourlyTaskIdentity]
  let unreadableFiles: Int
}

enum CodexTaskLogReader {
  private struct Evidence {
    var latest: Date
    var result: (Date, String)?
    var request: (Date, String)?
    var execution: Bool
  }

  // Stream full logs so a busy hour isn't lost to a fixed-size tail. Only the
  // requested time range is retained; no prompts or tool outputs are persisted.
  static func scan(root: URL, start: Date, end: Date, identities: [String: HourlyTaskIdentity],
    calendar: Calendar = .current) throws -> HourlyTaskScan {
    var files: [URL] = []
    var foundDirectory = false
    for folder in ["sessions", "archived_sessions"] {
      let directory = root.appendingPathComponent(folder)
      guard FileManager.default.fileExists(atPath: directory.path) else { continue }
      foundDirectory = true
      if let enumerator = FileManager.default.enumerator(at: directory,
        includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
          if let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
            modified >= start { files.append(url) }
        }
      }
    }
    guard foundDirectory else { throw CocoaError(.fileReadNoSuchFile) }
    var parents: [String: String] = [:]
    var titles: [String: String] = [:]
    var byHour: [Date: [String: Evidence]] = [:]
    var unreadable = 0
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let plainISO = ISO8601DateFormatter()
    for url in files.sorted(by: { $0.path < $1.path }) {
      do {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var buffer = Data()
        var thread: String?
        var excluded = false
        var cliSession = false
        func consume(_ line: Data) {
          guard let item = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
            let payload = item["payload"] as? [String: Any], let type = item["type"] as? String else { return }
          if type == "session_meta" {
            thread = payload["id"] as? String
            if let thread,
              let storedTitle = (payload["title"] as? String) ?? (payload["thread_title"] as? String),
              !storedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
              titles[thread] = storedTitle
            }
            let source = String(describing: payload["source"] ?? "")
            excluded = source.contains("guardian")
            cliSession = source == "exec"
            if let thread, let parent = payload["forked_from_id"] as? String { parents[thread] = parent }
            if let thread, let source = payload["source"] as? [String: Any],
              let subagent = source["subagent"] as? [String: Any],
              let spawn = subagent["thread_spawn"] as? [String: Any],
              let parent = spawn["parent_thread_id"] as? String { parents[thread] = parent }
            return
          }
          guard let thread, !excluded else { return }
          let kind = payload["type"] as? String ?? ""
          let role = payload["role"] as? String ?? ""
          let content = payload["content"] as? [[String: Any]] ?? []
          let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
          if cliSession, role == "user", text.contains("2+2"), text.contains("只需回答数字") {
            excluded = true
            return
          }
          if type == "response_item", kind == "message", role == "user", titles[thread] == nil {
            let candidate = HourlyTaskRules.sentence(text)
            if !candidate.isEmpty { titles[thread] = candidate }
          }
          guard let stamp = item["timestamp"] as? String,
            let date = iso.date(from: stamp) ?? plainISO.date(from: stamp), date >= start, date < end else { return }
          let isResponse = type == "response_item" && ["message", "function_call", "function_call_output", "custom_tool_call", "custom_tool_call_output"].contains(kind)
          let isResult = type == "event_msg" && kind == "task_complete"
          guard isResponse || isResult else { return }
          // Ignore injected user context and system prompts as activity evidence.
          if kind == "message", role == "user" {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if ["<", "# AGENTS.md", "The following is the Codex agent history"].contains(where: trimmed.hasPrefix) { return }
          }
          let hour = calendar.dateInterval(of: .hour, for: date)!.start
          var entry = byHour[hour]?[thread] ?? Evidence(latest: date, execution: false)
          entry.latest = max(entry.latest, date)
          if isResult || (kind == "message" && role == "assistant") {
            let candidate = HourlyTaskRules.sentence(isResult ? (payload["last_agent_message"] as? String ?? "") : text)
            if !candidate.isEmpty, entry.result == nil || date >= entry.result!.0 { entry.result = (date, candidate) }
          } else if kind == "message", role == "user" {
            let candidate = HourlyTaskRules.sentence(text)
            if !candidate.isEmpty, entry.request == nil || date >= entry.request!.0 { entry.request = (date, candidate) }
          } else { entry.execution = true }
          byHour[hour, default: [:]][thread] = entry
        }
        while let chunk = try handle.read(upToCount: 65_536), !chunk.isEmpty {
          buffer.append(chunk)
          while let newline = buffer.firstIndex(of: 10) {
            consume(Data(buffer[..<newline]))
            if excluded { buffer.removeAll(); break }
            buffer.removeSubrange(...newline)
          }
          if excluded { break }
        }
        // An unterminated final line may still be being written. Read it next time.
      } catch { unreadable += 1 }
    }
    var resolved = identities
    for thread in Set(byHour.values.flatMap { $0.keys }) {
      resolved[thread] = HourlyTaskRules.identity(thread: thread, parents: parents, titles: titles, saved: identities)
    }
    let snapshots = byHour.map { hour, entries in
      var grouped: [String: HourlyTaskProgress] = [:]
      for (thread, e) in entries {
        guard let task = resolved[thread] else { continue }
        let progress: String
        let evidenceAt: Date
        let kind: String
        if let result = e.result, let request = e.request, result.0 >= request.0 {
          progress = HourlyTaskRules.summary(request: request.1, result: result.1)
          evidenceAt = result.0; kind = "本小时问题与助手进展"
        } else if let result = e.result {
          progress = result.1; evidenceAt = result.0; kind = "本小时助手回复摘录"
        } else if let request = e.request {
          progress = "跟进：\(request.1)"; evidenceAt = request.0; kind = "本小时请求，尚无结果说明"
        } else {
          progress = "本小时仍在执行，尚无结果说明"; evidenceAt = e.latest; kind = "本小时执行事件"
        }
        var row = HourlyTaskProgress(task: task, progress: progress, evidenceAt: evidenceAt,
          threadIDs: [thread], evidenceKind: kind)
        if let existing = grouped[task.id] {
          if existing.evidenceAt > row.evidenceAt { row = existing }
          row.threadIDs = Array(Set(existing.threadIDs + [thread])).sorted()
        }
        grouped[task.id] = row
      }
      return HourlyTaskSnapshot(start: hour, rows: grouped.values.sorted { $0.task.tag < $1.task.tag })
    }.sorted { $0.start < $1.start }
    return HourlyTaskScan(snapshots: snapshots, identities: resolved, unreadableFiles: unreadable)
  }
}

enum OrbClock {
  static func east8(_ date: Date) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
  }
}
