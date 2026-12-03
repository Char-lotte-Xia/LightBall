import AppKit
import Combine
import Foundation

@MainActor
final class HourlyReviewScheduler: ObservableObject {
  static let shared = HourlyReviewScheduler()

  private enum Keys {
    static let enabled = "hourlyReview.enabled"
    static let intervalMinutes = "hourlyReview.intervalMinutes"
    static let activeStartHour = "hourlyReview.activeStartHour"
    static let activeEndHour = "hourlyReview.activeEndHour"
    static let projectSuggestions = "hourlyReview.projectSuggestions"
    static let lastPromptAt = "hourlyReview.lastPromptAt"
  }

  @Published var isEnabled: Bool {
    didSet { defaults.set(isEnabled, forKey: Keys.enabled) }
  }
  @Published var intervalMinutes: Int {
    didSet { defaults.set(intervalMinutes, forKey: Keys.intervalMinutes) }
  }
  @Published var activeStartHour: Int {
    didSet { defaults.set(Self.clampedHour(activeStartHour), forKey: Keys.activeStartHour) }
  }
  @Published var activeEndHour: Int {
    didSet { defaults.set(Self.clampedHour(activeEndHour), forKey: Keys.activeEndHour) }
  }
  @Published var projectSuggestionsText: String {
    didSet { defaults.set(projectSuggestionsText, forKey: Keys.projectSuggestions) }
  }

  static let allowedIntervals = [30, 60, 90]
  static let hours = Array(0...23)

  var projectSuggestions: [String] {
    var seen = Set<String>()
    return
      projectSuggestionsText
      .split(separator: ",")
      .compactMap { value in
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return nil }
        return trimmed
      }
  }

  private let defaults: UserDefaults
  private var timer: Timer?
  private var isPreparingReview = false

  private init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    isEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
    let savedInterval = defaults.integer(forKey: Keys.intervalMinutes)
    intervalMinutes = Self.allowedIntervals.contains(savedInterval) ? savedInterval : 60
    activeStartHour = defaults.object(forKey: Keys.activeStartHour) as? Int ?? 9
    activeEndHour = defaults.object(forKey: Keys.activeEndHour) as? Int ?? 22
    projectSuggestionsText = defaults.string(forKey: Keys.projectSuggestions) ?? ""
  }

  func start() {
    guard timer == nil else { return }
    if defaults.object(forKey: Keys.lastPromptAt) == nil {
      defaults.set(Date(), forKey: Keys.lastPromptAt)
    }
    let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.checkIfDue() }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
    checkIfDue()
  }

  func stop() {
    timer?.invalidate()
    timer = nil
  }

  func promptNow() {
    prepareReview(at: Date())
  }

  func present(reviewID: Int64) {
    FocusOrbPanelController.shared.show(.record, reviewID: reviewID)
  }

  func confirmSuggestedReview(reviewID: Int64) {
    Task.detached(priority: .utility) {
      guard let review = StorageManager.shared.fetchHourlyReview(id: reviewID) else { return }
      _ = StorageManager.shared.confirmHourlyReview(
        id: reviewID,
        title: review.displayTitle,
        summary: review.displaySummary,
        notes: review.notes,
        project: review.project,
        activityType: review.activityType,
        isCompleted: review.isCompleted,
        carriedFromReviewIDs: review.carriedFromReviewIDs
      )
    }
  }

  func skip(reviewID: Int64) {
    Task.detached(priority: .utility) {
      _ = StorageManager.shared.skipHourlyReview(id: reviewID)
    }
  }

  private func checkIfDue(now: Date = Date()) {
    guard isEnabled, !isPreparingReview, isInsideActiveHours(now) else { return }
    let lastPromptAt = defaults.object(forKey: Keys.lastPromptAt) as? Date ?? now
    if intervalMinutes == 60 {
      let hourStart = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
      guard lastPromptAt < hourStart else { return }
      prepareReview(at: hourStart)
      return
    }
    guard now.timeIntervalSince(lastPromptAt) >= Double(intervalMinutes * 60) else { return }
    prepareReview(at: now)
  }

  private func prepareReview(at periodEnd: Date) {
    guard !isPreparingReview else { return }
    let end = Calendar.current.dateInterval(of: .hour, for: periodEnd)!.start
    defaults.set(periodEnd, forKey: Keys.lastPromptAt)
    HourlyTaskJournalModel.shared.refresh()
    FocusOrbPanelController.shared.showRecordHour(start: end.addingTimeInterval(-3600))
  }

  private func isInsideActiveHours(_ date: Date) -> Bool {
    let hour = Calendar.current.component(.hour, from: date)
    let start = Self.clampedHour(activeStartHour)
    let end = Self.clampedHour(activeEndHour)
    if start == end { return true }
    if start < end { return hour >= start && hour < end }
    return hour >= start || hour < end
  }

  private static func clampedHour(_ value: Int) -> Int {
    min(23, max(0, value))
  }
}
