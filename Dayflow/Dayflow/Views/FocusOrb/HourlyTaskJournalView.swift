import SwiftUI
import Combine

@MainActor
final class HourlyTaskJournalModel: ObservableObject {
  static let shared = HourlyTaskJournalModel()
  @Published private(set) var hour = Calendar.current.dateInterval(of: .hour, for: Date())!.start
  @Published var rows: [HourlyTaskProgress] = []
  @Published private(set) var board: [HourlyTaskProgress] = []
  @Published private(set) var isLoading = false
  @Published private(set) var message: String?
  @Published private(set) var boardUpdatedAt: Date?
  @Published private(set) var saveCelebration = 0
  private var archive = HourlyTaskArchive()
  private var storageReady = true
  private var loadedHour: Date?
  private var checkedHours = Set<Date>()
  private var timer: Timer?
  private var draftSaveTask: Task<Void, Never>?
  private let file: URL

  private init() {
    let preview = Bundle.main.bundleIdentifier == "ai.open.dayflow.research-preview"
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    file = base.appendingPathComponent(preview ? "DayflowResearchPreview" : "Dayflow")
      .appendingPathComponent("hourly-task-journal.json")
    do { archive = try HourlyTaskArchive.load(from: file) }
    catch { storageReady = false; message = "记录文件无法读取，已保留原文件。" }
    rows = archive.hours.first { $0.start == hour }?.rows ?? []
    updateBoard()
  }

  func start() {
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        let current = Calendar.current.dateInterval(of: .hour, for: Date())!.start
        if self.loadedHour != current { self.refresh() }
      }
    }
    refresh()
  }

  func select(_ date: Date) {
    stashDraft()
    hour = Calendar.current.dateInterval(of: .hour, for: date)!.start
    rows = archive.hours.first { $0.start == hour }?.rows ?? []
    if archive.hours.first(where: { $0.start == hour }) == nil, !checkedHours.contains(hour) { refresh() }
  }

  func openCurrentHour() {
    select(Date())
    start()
  }

  func refresh() {
    guard !isLoading, storageReady else { return }
    stashDraft()
    isLoading = true
    message = nil
    let now = Date()
    let currentHour = Calendar.current.dateInterval(of: .hour, for: now)!.start
    let start = min(hour, Calendar.current.startOfDay(for: now))
    let saved = archive.identities
    let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    Task {
      do {
        let scan = try await Task.detached(priority: .utility) {
          try CodexTaskLogReader.scan(root: root, start: start, end: now, identities: saved)
        }.value
        archive.identities.merge(scan.identities) { _, new in new }
        archive.merge(scan.snapshots)
        for index in archive.hours.indices where archive.hours[index].start < currentHour {
          archive.hours[index].confirmed = true
        }
        try archive.save(to: file)
        checkedHours.insert(hour)
        let newHour = loadedHour != currentHour
        loadedHour = currentHour
        rows = archive.hours.first { $0.start == hour }?.rows ?? []
        // The board is refreshed only on an hour boundary, first load, or save.
        if newHour {
          updateBoard()
        }
        if scan.unreadableFiles > 0 { message = "有 \(scan.unreadableFiles) 个日志暂不可读，当前结果可能不完整。" }
      } catch { message = "读取或保存失败：\(error.localizedDescription)" }
      isLoading = false
    }
  }

  func confirm() {
    guard storageReady, !isLoading else { return }
    stashDraft(confirmed: true)
    do {
      try archive.save(to: file)
      updateBoard()
      message = "已保存本小时，任务板已更新。"
      saveCelebration += 1
    } catch { message = "保存失败：\(error.localizedDescription)" }
  }

  func saveDraftSoon() {
    draftSaveTask?.cancel()
    draftSaveTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(500))
      guard !Task.isCancelled else { return }
      flushDraft()
    }
  }

  func flushDraft() {
    guard storageReady else { return }
    stashDraft()
    do { try archive.save(to: file) }
    catch { message = "草稿保存失败：\(error.localizedDescription)" }
  }

  private func stashDraft(confirmed: Bool = false) {
    guard !rows.isEmpty else { return }
    if let index = archive.hours.firstIndex(where: { $0.start == hour }) {
      archive.hours[index].rows = rows
      archive.hours[index].confirmed = archive.hours[index].confirmed || confirmed
    } else {
      archive.hours.append(HourlyTaskSnapshot(start: hour, rows: rows, confirmed: confirmed))
    }
  }

  private func updateBoard() {
    let day = Calendar.current.startOfDay(for: Date())
    let end = Calendar.current.date(byAdding: .day, value: 1, to: day)!
    var latest: [String: HourlyTaskProgress] = [:]
    for snapshot in archive.hours.sorted(by: { $0.start < $1.start })
      where snapshot.confirmed && snapshot.start >= day && snapshot.start < end {
      for row in snapshot.rows { latest[row.id] = row }
    }
    board = latest.values.sorted { $0.evidenceAt > $1.evidenceAt }
    boardUpdatedAt = Date()
  }
}

struct OrbClockStrip: View {
  let countdown: String
  let date: Date

  var body: some View {
    HStack(spacing: 7) {
      Text(countdown).foregroundStyle(.secondary)
      Text("·").foregroundStyle(.tertiary)
      Text("\(OrbClock.east8(date)) UTC+8")
        .foregroundStyle(.primary.opacity(0.85))
    }
    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
    .monospacedDigit()
    .padding(.horizontal, 9)
    .frame(height: 24)
    .background(.ultraThinMaterial, in: Capsule())
    .overlay(Capsule().stroke(Color.white.opacity(0.13), lineWidth: 0.7))
    .help("距离下个整点 · 东八区当前时间")
  }
}

private struct HourlyTaskTag: View {
  let task: HourlyTaskIdentity
  var body: some View {
    HStack(spacing: 5) {
      Circle().fill(Color(hue: task.hue, saturation: 0.62, brightness: 0.9))
        .frame(width: 7, height: 7)
      Text("#\(task.tag)")
        .font(.system(size: 10.5, weight: .semibold))
        .lineLimit(1)
    }
    .help("#\(task.tag)")
  }
}

struct HourlyTaskProgressView: View {
  @ObservedObject var journal = HourlyTaskJournalModel.shared

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 6) {
        Button { journal.select(journal.hour.addingTimeInterval(-3600)) } label: {
          Image(systemName: "chevron.left")
        }
        .help("上一小时")
        Text(journal.hour, format: .dateTime.month().day().hour().minute())
          .font(.system(size: 10.5, weight: .medium, design: .monospaced))
        Spacer(minLength: 0)
        Button { journal.select(journal.hour.addingTimeInterval(3600)) } label: {
          Image(systemName: "chevron.right")
        }
        .disabled(journal.hour.addingTimeInterval(3600) > Date())
        .help("下一小时")
        Button { journal.refresh() } label: { Image(systemName: "arrow.clockwise") }
          .help("更新这一小时的进展")
      }
      .buttonStyle(.plain)
      .disabled(journal.isLoading)

      ScrollView {
        LazyVStack(alignment: .leading, spacing: 7) {
          if journal.rows.isEmpty {
            Text(journal.isLoading ? "正在读取本小时记录…" : "这一小时暂无任务记录")
              .font(.system(size: 11.5)).foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.vertical, 14)
          }
          ForEach($journal.rows) { $row in
            HStack(spacing: 7) {
              HourlyTaskTag(task: row.task).frame(width: 85, alignment: .leading)
              TextField("本小时进展", text: Binding(
                get: { row.progress },
                set: { row.progress = $0; row.edited = true; journal.saveDraftSoon() }))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .help("\(row.progress)\n\(row.evidenceKind)")
            }
            .padding(.horizontal, 8)
            .frame(height: 34)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
          }
        }
      }
      .frame(height: 154)
      .disabled(journal.isLoading)

      HStack(spacing: 8) {
        Text("本小时 · 可编辑")
          .font(.system(size: 10)).foregroundStyle(.secondary)
        Spacer()
        Button { journal.confirm() } label: {
          Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white).frame(width: 28, height: 28)
            .background(Color.blue, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(journal.isLoading || journal.rows.isEmpty)
        .help("保存本小时并更新任务板")
        .saveCelebration(trigger: journal.saveCelebration, color: .blue)
      }
      if let message = journal.message {
        Text(message).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
      }
    }
    .frame(height: 246, alignment: .top)
    .onAppear { journal.start() }
  }
}

struct HourlyTaskBoardView: View {
  @ObservedObject var journal = HourlyTaskJournalModel.shared
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("今日任务板").font(.system(size: 13, weight: .semibold))
        Spacer()
        Text("按小时更新").font(.system(size: 10)).foregroundStyle(.secondary)
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 12) {
          if journal.board.isEmpty {
            Text("已结束或已保存小时的进展会汇总在这里。")
              .font(.system(size: 11.5)).foregroundStyle(.secondary)
          }
          ForEach(journal.board) { row in
            VStack(alignment: .leading, spacing: 5) {
              HStack {
                HourlyTaskTag(task: row.task)
                Spacer()
                Text(row.evidenceAt, style: .time).font(.system(size: 10)).foregroundStyle(.secondary)
              }
              Text(row.progress).font(.system(size: 12)).lineLimit(3)
              Divider().opacity(0.3)
            }
          }
        }
      }
    }
    .onAppear { journal.start() }
  }
}
