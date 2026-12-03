import XCTest

@testable import Dayflow

final class HourlyReviewSuggestionBuilderTests: XCTestCase {
  func testConfirmedSummaryOverridesOriginalSuggestion() {
    let review = HourlyReviewDraft(
      id: 1,
      periodStart: Date(timeIntervalSince1970: 0),
      periodEnd: Date(timeIntervalSince1970: 3_600),
      status: .confirmed,
      suggestedTitle: "Suggested",
      finalTitle: "Final",
      suggestedSummary: "Original summary",
      finalSummary: "Corrected summary",
      notes: "",
      project: "Project",
      activityType: .research,
      sourceCardIDs: [],
      confidence: 0.8,
      isCompleted: true,
      carriedFromReviewIDs: [])

    XCTAssertEqual(review.displayTitle, "Final")
    XCTAssertEqual(review.displaySummary, "Corrected summary")
  }

  func testLongestActivityDrivesTitleProjectAndType() {
    let suggestion = HourlyReviewSuggestionBuilder.build(
      cards: [
        card(
          id: 1, start: 0, end: 2_400, title: "Implement data parser",
          summary: "Refactored the Swift module", category: "WAM", subcategory: "Coding"),
        card(
          id: 2, start: 2_400, end: 3_600, title: "Read messages",
          summary: "Project updates", category: "Admin", subcategory: "Email"),
      ],
      periodStart: 0,
      periodEnd: 3_600
    )

    XCTAssertEqual(suggestion.title, "Implement data parser")
    XCTAssertEqual(suggestion.summary, "Refactored the Swift module")
    XCTAssertEqual(suggestion.project, "WAM")
    XCTAssertEqual(suggestion.activityType, .coding)
    XCTAssertEqual(suggestion.confidence, 1, accuracy: 0.001)
  }

  func testOverlappingCardsDoNotInflateCoverageConfidence() {
    let suggestion = HourlyReviewSuggestionBuilder.build(
      cards: [
        card(id: 1, start: 0, end: 2_700, title: "Code", category: "Project A"),
        card(id: 2, start: 1_800, end: 3_600, title: "Experiment", category: "Project A"),
      ],
      periodStart: 0,
      periodEnd: 3_600
    )

    XCTAssertEqual(suggestion.confidence, 1, accuracy: 0.001)
    XCTAssertEqual(suggestion.sourceCardIDs, [1, 2])
  }

  func testMixedPeriodKeepsTwoActivitiesWhenNeitherDominates() {
    let suggestion = HourlyReviewSuggestionBuilder.build(
      cards: [
        card(
          id: 1, start: 0, end: 1_800, title: "Implement parser",
          summary: "Added schema validation", category: "Project A", subcategory: "Coding"),
        card(
          id: 2, start: 1_800, end: 3_600, title: "Review paper",
          summary: "Captured evaluation notes", category: "Project A", subcategory: "Research"),
      ],
      periodStart: 0,
      periodEnd: 3_600
    )

    XCTAssertEqual(suggestion.title, "Implement parser / Review paper")
    XCTAssertEqual(suggestion.summary, "Added schema validation | Captured evaluation notes")
  }

  func testEmptyPeriodProducesAnEditableLowConfidenceDraft() {
    let suggestion = HourlyReviewSuggestionBuilder.build(
      cards: [],
      periodStart: 0,
      periodEnd: 3_600
    )

    XCTAssertEqual(suggestion.activityType, .other)
    XCTAssertEqual(suggestion.project, "")
    XCTAssertEqual(suggestion.confidence, 0)
    XCTAssertTrue(suggestion.sourceCardIDs.isEmpty)
  }

  func testCodexSuggestionUsesEveryWorkspaceAndLimitsTitleToTenWords() {
    let suggestion = CodexHourlySuggestionBuilder.build(
      activities: [
        CodexHourlyActivity(
          threadID: "latest",
          title: "Refine the floating record panel and connect every Codex project directory safely",
          project: "Dayflow",
          workingDirectory: "/workspace/dayflow",
          updatedAt: Date(timeIntervalSince1970: 200)),
        CodexHourlyActivity(
          threadID: "other",
          title: "Debug the latest robot evaluation path",
          project: "LingBot-VA",
          workingDirectory: "/workspace/lingbot",
          updatedAt: Date(timeIntervalSince1970: 100)),
      ])

    XCTAssertEqual(suggestion?.title.split(separator: " ").count, 10)
    XCTAssertEqual(suggestion?.project, "Dayflow")
    XCTAssertEqual(suggestion?.activityType, .coding)
  }

  func testReviewTagsUseProjectAndActivityType() {
    XCTAssertEqual(
      HourlyReviewTagBuilder.tags(project: "Dayflow Research", activityType: .coding),
      ["#dayflow-research", "#coding"])
  }

  func testDailyTaskTimeMergesHoursByProject() {
    let first = review(
      id: 1, start: 0, end: 3_600, title: "Implement panel", project: "Dayflow")
    let second = review(
      id: 2, start: 3_600, end: 7_200, title: "Connect Codex", project: "Dayflow")
    let summaries = DailyTaskTimeSummaryBuilder.build(
      reviews: [first, second],
      dayStart: Date(timeIntervalSince1970: 0),
      dayEnd: Date(timeIntervalSince1970: 86_400))

    XCTAssertEqual(summaries.count, 1)
    XCTAssertEqual(summaries[0].totalSeconds, 7_200, accuracy: 0.001)
    XCTAssertEqual(summaries[0].segments.count, 1)
  }

  private func card(
    id: Int64,
    start: Int,
    end: Int,
    title: String,
    summary: String = "",
    category: String,
    subcategory: String = ""
  ) -> HourlyReviewSourceCard {
    HourlyReviewSourceCard(
      id: id,
      startTimestamp: start,
      endTimestamp: end,
      title: title,
      summary: summary,
      category: category,
      subcategory: subcategory
    )
  }

  private func review(
    id: Int64,
    start: TimeInterval,
    end: TimeInterval,
    title: String,
    project: String
  ) -> HourlyReviewDraft {
    HourlyReviewDraft(
      id: id,
      periodStart: Date(timeIntervalSince1970: start),
      periodEnd: Date(timeIntervalSince1970: end),
      status: .confirmed,
      suggestedTitle: title,
      finalTitle: nil,
      suggestedSummary: title,
      finalSummary: nil,
      notes: "",
      project: project,
      activityType: .coding,
      sourceCardIDs: [],
      confidence: 1,
      isCompleted: true,
      carriedFromReviewIDs: [])
  }
}
