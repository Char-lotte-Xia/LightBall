import Foundation

@main
struct HourlyTaskJournalChecks {
  static func main() throws {
    let iso = ISO8601DateFormatter()
    let start = iso.date(from: "2026-11-18T08:00:00Z")!
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("dayflow-hour-checks-\(UUID())")
    let sessions = root.appendingPathComponent("sessions")
    try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    func meta(_ id: String, parent: String? = nil, source: Any = "vscode") -> [String: Any] {
      var payload: [String: Any] = ["id": id, "source": source]
      if let parent { payload["forked_from_id"] = parent }
      return ["timestamp": "2026-11-18T07:00:00Z", "type": "session_meta", "payload": payload]
    }
    func message(_ stamp: String, _ role: String, _ text: String) -> [String: Any] {
      ["timestamp": stamp, "type": "response_item", "payload": ["type": "message", "role": role,
        "content": [["type": role == "user" ? "input_text" : "output_text", "text": text]]]]
    }
    func write(_ name: String, _ events: [[String: Any]]) throws {
      var data = Data()
      for event in events { data.append(try JSONSerialization.data(withJSONObject: event)); data.append(10) }
      data.append(Data("{unfinished".utf8))
      try data.write(to: sessions.appendingPathComponent(name + ".jsonl"))
    }
    try write("a", [meta("root-task"),
      message("2026-11-18T07:55:00Z", "user", "调试机械臂控制链路"),
      message("2026-11-18T07:59:59Z", "assistant", "此前修复的结果不能进入本小时"),
      message("2026-11-18T08:01:00Z", "assistant", "昨天已经部署了旧版。\n本小时修复相机掉帧。下一步继续测试。"),
      ["timestamp": "2026-11-18T09:05:00Z", "type": "response_item", "payload": ["type": "function_call_output", "output": "still running"]],
      message("2026-11-18T10:00:00Z", "assistant", "超出窗口的结果不能出现")])
    try write("b", [meta("child-task", parent: "root-task"),
      message("2026-11-18T08:09:00Z", "user", "请验证三相机同步问题"),
      message("2026-11-18T08:10:00Z", "assistant", "通过三相机同步测试。")])
    try write("worker", [meta("worker-task", source: ["subagent": ["thread_spawn": ["parent_thread_id": "root-task"]]]),
      message("2026-11-18T08:05:00Z", "assistant", "完成相机驱动检查。")])
    try write("c", [meta("unrelated-task"),
      message("2026-11-18T08:20:00Z", "user", "请检查训练日志中的错误")])
    try write("guardian", [meta("approval", source: ["subagent": ["other": "guardian"]]),
      message("2026-11-18T08:30:00Z", "assistant", "不要让审批噪声生成任务")])
    try write("probe", [meta("probe", source: "exec"),
      message("2026-11-18T08:29:00Z", "user", "2+2 等于多少？只需回答数字。"),
      message("2026-11-18T08:30:00Z", "assistant", "不要让 CLI 探针生成任务")])
    try write("real-cli", [meta("cli-task", source: "exec"),
      message("2026-11-18T08:30:00Z", "user", "修复命令行启动脚本"),
      message("2026-11-18T08:31:00Z", "assistant", "修复命令行启动脚本错误。")])
    try write("instructions", [meta("only-context"),
      message("2026-11-18T08:30:00Z", "user", "# AGENTS.md instructions\n不要把上下文注入算成用户进展")])
    let scan = try CodexTaskLogReader.scan(root: root, start: start, end: start.addingTimeInterval(7200), identities: [:], calendar: calendar)
    precondition(scan.snapshots.count == 2)
    let first = scan.snapshots[0]
    precondition(first.rows.count == 3, "forks merge; unrelated and real CLI tasks remain")
    let merged = first.rows.first { $0.id == "root-task" }!
    precondition(merged.threadIDs.count == 3)
    precondition(merged.progress == "提问：请验证三相机同步问题；进展：通过三相机同步测试")
    precondition(scan.snapshots[1].rows[0].progress == "本小时仍在执行，尚无结果说明")
    precondition(merged.task.hue == scan.snapshots[1].rows[0].task.hue)
    precondition(HourlyTaskRules.sentence("昨天已完成历史任务。\n本小时修复掉帧。") == "本小时修复掉帧")
    precondition(HourlyTaskRules.sentence("我会继续检查错误原因") == "")
    precondition(HourlyTaskRules.sentence("列出所有进程：") == "")
    precondition(HourlyTaskRules.sentence("规则验证已通过：历史内容不应混入新一小时。") == "规则验证已通过")
    precondition(HourlyTaskRules.sentence("# AGENTS.md instructions\n不要作为任务") == "")
    precondition(HourlyTaskRules.titleTag("【模型能做啥】 Gemini zeroshot 代码编辑") == "模型能做啥")
    precondition(HourlyTaskRules.titleTag("没有主标题") == nil)
    precondition(HourlyTaskRules.identity(thread: "new-thread", parents: [:],
      titles: ["new-thread": "【主线任务】 修复启动逻辑"], saved: [:]).tag == "主线任务")
    precondition(HourlyTaskRules.summary(request: "修复 Gemini zeroshot 的启动问题",
      result: "已定位并修复启动参数") == "提问：修复 Gemini zeroshot 的启动问题；进展：已定位并修复启动参数")
    precondition(OrbClock.east8(iso.date(from: "2026-11-18T23:30:00Z")!) == "07:30")
    var archive = HourlyTaskArchive()
    archive.identities = scan.identities
    archive.merge(scan.snapshots)
    archive.hours[0].rows[0].edited = true
    archive.hours[0].rows[0].progress = "用户修改的进展"
    archive.merge(scan.snapshots)
    let file = root.appendingPathComponent("saved.json")
    try archive.save(to: file)
    let restored = try HourlyTaskArchive.load(from: file)
    precondition(restored.hours[0].rows.contains { $0.progress == "用户修改的进展" })
    precondition(restored.identities["child-task"]!.hue == merged.task.hue)
    let again = try CodexTaskLogReader.scan(root: root, start: start, end: start.addingTimeInterval(7200), identities: restored.identities, calendar: calendar)
    precondition(again.identities["child-task"] == merged.task)
    print("PASS: hour boundaries, no historical carryover, fork merge, stable colors, noise exclusion, user edits, persistence, UTC+8 date rollover")
    if CommandLine.arguments.contains("--live") {
      let now = Date()
      let localStart = Calendar.current.startOfDay(for: now)
      let live = try CodexTaskLogReader.scan(root: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex"), start: localStart, end: now, identities: [:])
      print("Live scan: \(live.snapshots.count) hours, \(live.identities.count) threads, \(live.unreadableFiles) unreadable files")
      for snapshot in live.snapshots.suffix(2) {
        print("Hour: \(snapshot.start)")
        for row in snapshot.rows { print("#\(row.task.tag) \(row.progress)") }
      }
    }
  }
}
