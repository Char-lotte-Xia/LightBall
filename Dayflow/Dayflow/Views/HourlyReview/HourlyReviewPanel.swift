import AppKit
import SwiftUI

@MainActor
final class HourlyReviewPanelController {
  static let shared = HourlyReviewPanelController()

  private var panel: NSPanel?
  private var currentReviewID: Int64?

  func show(reviewID: Int64) {
    Task {
      let review = await Task.detached(priority: .userInitiated) {
        StorageManager.shared.fetchHourlyReview(id: reviewID)
      }.value
      guard let review else { return }
      show(review: review)
    }
  }

  func show(review: HourlyReviewDraft) {
    currentReviewID = review.id
    Task {
      let calendar = Calendar.current
      let dayStart = calendar.startOfDay(for: review.periodEnd)
      let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? review.periodEnd
      let recentReviews = await Task.detached(priority: .userInitiated) {
        StorageManager.shared.fetchHourlyReviews(periodStart: dayStart, periodEnd: dayEnd)
      }.value
      present(review: review, recentReviews: recentReviews)
    }
  }

  private func present(review: HourlyReviewDraft, recentReviews: [HourlyReviewDraft]) {
    panel?.close()
    currentReviewID = review.id

    let view = HourlyReviewPromptView(
      review: review,
      recentReviews: recentReviews,
      projectSuggestions: HourlyReviewScheduler.shared.projectSuggestions,
      onSelectReview: { [weak self] selectedReview in
        self?.show(review: selectedReview)
      },
      onSave: { [weak self] title, summary, notes, project, activityType, isCompleted in
        Task {
          let didSave = await Task.detached(priority: .utility) {
            StorageManager.shared.confirmHourlyReview(
              id: review.id,
              title: title,
              summary: summary,
              notes: notes,
              project: project,
              activityType: activityType,
              isCompleted: isCompleted,
              carriedFromReviewIDs: review.carriedFromReviewIDs
            )
          }.value
          guard didSave, self?.currentReviewID == review.id else { return }
          let updatedReview = await Task.detached(priority: .userInitiated) {
            StorageManager.shared.fetchHourlyReview(id: review.id)
          }.value
          guard let updatedReview, self?.currentReviewID == review.id else { return }
          self?.show(review: updatedReview)
        }
      },
      onSkip: { [weak self] in
        Task.detached(priority: .utility) {
          _ = StorageManager.shared.skipHourlyReview(id: review.id)
        }
        self?.panel?.close()
      }
    )
    let hostingController = NSHostingController(rootView: view)
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 780, height: 520),
      styleMask: [.titled, .closable, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    panel.title = String(localized: "Activity check-in")
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.isFloatingPanel = true
    panel.level = .floating
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    panel.contentViewController = hostingController
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    self.panel = panel
  }
}
