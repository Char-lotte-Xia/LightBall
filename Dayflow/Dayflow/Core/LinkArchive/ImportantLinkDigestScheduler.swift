import Combine
import Foundation

enum ImportantLinkDigestError: LocalizedError {
  case noLinks
  case emptyResponse

  var errorDescription: String? {
    switch self {
    case .noLinks:
      return String(localized: "There are no unorganized links yet.")
    case .emptyResponse:
      return String(localized: "The AI provider returned an empty digest.")
    }
  }
}

@MainActor
final class ImportantLinkDigestScheduler: ObservableObject {
  static let shared = ImportantLinkDigestScheduler()

  private enum Keys {
    static let enabled = "importantLinks.nightlyDigestEnabled"
    static let attemptDay = "importantLinks.attemptDay"
    static let attemptCount = "importantLinks.attemptCount"
  }

  @Published var isEnabled: Bool {
    didSet {
      defaults.set(isEnabled, forKey: Keys.enabled)
      if isEnabled { checkIfDue() }
    }
  }
  @Published private(set) var isRunning = false

  private let defaults: UserDefaults
  private var timer: Timer?
  private var isChecking = false

  private init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    isEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
  }

  func start() {
    guard timer == nil else { return }
    let timer = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in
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

  func organizeNow() async throws -> ImportantLinkDigest {
    guard !isRunning, !isChecking else { throw ImportantLinkDigestError.noLinks }
    isChecking = true
    defer { isChecking = false }
    let links = await loadUndigestedLinks(before: nil)
    guard !links.isEmpty else { throw ImportantLinkDigestError.noLinks }
    let day = ImportantLinkDigestSchedule.dayString(for: Date())
    return try await generateDigest(day: day, links: links)
  }

  private func checkIfDue(now: Date = Date()) {
    guard isEnabled, !isRunning, !isChecking else { return }
    let target = ImportantLinkDigestSchedule.target(now: now)
    guard StorageManager.shared.fetchImportantLinkDigest(forDay: target.day)?.status != .success else {
      return
    }

    isChecking = true
    Task {
      defer { isChecking = false }
      let links = await loadUndigestedLinks(before: target.cutoff)
      guard !links.isEmpty, reserveAttempt(for: target.day) else { return }
      do {
        _ = try await generateDigest(day: target.day, links: links)
      } catch {
        StorageManager.shared.saveImportantLinkDigestFailure(
          day: target.day,
          error: error.localizedDescription,
          linkCount: links.count)
      }
    }
  }

  private func loadUndigestedLinks(before cutoff: Date?) async -> [ImportantLinkItem] {
    await Task.detached(priority: .utility) {
      StorageManager.shared.fetchUndigestedImportantLinks(before: cutoff, limit: 20)
    }.value
  }

  private func generateDigest(day: String, links: [ImportantLinkItem]) async throws
    -> ImportantLinkDigest
  {
    isRunning = true
    defer { isRunning = false }

    let prompt = ImportantLinkDigestPromptBuilder.prompt(day: day, links: links)
    let rawResponse = try await LLMService.shared.generateText(prompt: prompt)
    let summary = Self.cleanResponse(rawResponse)
    guard !summary.isEmpty else { throw ImportantLinkDigestError.emptyResponse }

    try await Task.detached(priority: .utility) {
      try StorageManager.shared.saveImportantLinkDigest(
        day: day,
        summary: summary,
        linkIDs: links.map(\.id))
    }.value

    let digest = ImportantLinkDigest(
      day: day,
      status: .success,
      summaryMarkdown: summary,
      linkCount: links.count,
      errorMessage: "",
      updatedAt: Date())
    _ = await NotificationService.shared.notifyImportantLinkDigest(digest)
    return digest
  }

  private func reserveAttempt(for day: String) -> Bool {
    let previousDay = defaults.string(forKey: Keys.attemptDay)
    let previousCount = previousDay == day ? defaults.integer(forKey: Keys.attemptCount) : 0
    guard previousCount < 3 else { return false }
    defaults.set(day, forKey: Keys.attemptDay)
    defaults.set(previousCount + 1, forKey: Keys.attemptCount)
    return true
  }

  private static func cleanResponse(_ response: String) -> String {
    var value = response.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.hasPrefix("```"), value.hasSuffix("```") {
      value = String(value.dropFirst(3).dropLast(3))
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if value.lowercased().hasPrefix("markdown\n") {
        value = String(value.dropFirst("markdown\n".count))
      }
    }
    return value
  }
}
