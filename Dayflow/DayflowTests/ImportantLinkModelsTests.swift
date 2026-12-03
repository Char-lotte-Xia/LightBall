import Foundation
import Testing

@testable import Dayflow

struct ImportantLinkModelsTests {
  @Test func normalizesWebLinks() {
    #expect(
      ImportantLinkURLNormalizer.normalize("EXAMPLE.com/path#section")?.absoluteString
        == "https://example.com/path")
    #expect(
      ImportantLinkURLNormalizer.normalize("https://Example.COM/")?.absoluteString
        == "https://example.com")
  }

  @Test func rejectsNonWebSchemes() {
    #expect(ImportantLinkURLNormalizer.normalize("file:///tmp/private.txt") == nil)
    #expect(ImportantLinkURLNormalizer.normalize("javascript:alert(1)") == nil)
  }

  @Test func parsesOneBoxComposerInput() {
    let parsed = ImportantLinkComposerParser.parse(
      "https://example.com/paper\n对下一轮评测很重要")
    #expect(parsed?.url == "https://example.com/paper")
    #expect(parsed?.note == "对下一轮评测很重要")
  }

  @Test func promptPreservesEvidenceAndSources() {
    let link = ImportantLinkItem(
      id: 1,
      url: "https://example.com/paper",
      normalizedURL: "https://example.com/paper",
      title: "Paper",
      note: "对评测设计很重要",
      contentExcerpt: "Only supplied evidence.",
      createdAt: Date(),
      digestDay: nil)
    let prompt = ImportantLinkDigestPromptBuilder.prompt(day: "2026-11-18", links: [link])

    #expect(prompt.contains("对评测设计很重要"))
    #expect(prompt.contains("https://example.com/paper"))
    #expect(prompt.contains("Do not invent claims"))
  }

  @Test func scheduleUsesTonightAfterNineAndYesterdayBeforeNine() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let morning = calendar.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 8))!
    let evening = calendar.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 21))!

    #expect(ImportantLinkDigestSchedule.target(now: morning, calendar: calendar).day == "2026-11-17")
    #expect(ImportantLinkDigestSchedule.target(now: evening, calendar: calendar).day == "2026-11-18")
  }

  @Test func suggestsArchiveTagsFromFieldContentAndHost() {
    let tags = ArchiveTagSuggester.suggestions(
      field: "Robot Learning",
      note: "Paper about evaluation datasets",
      url: "https://arxiv.org/abs/1234.5678")

    #expect(tags.contains("#robot-learning"))
    #expect(tags.contains("#paper"))
    #expect(tags.contains("#evaluation"))
    #expect(tags.contains("#dataset"))
    #expect(tags.contains("#arxiv"))
  }
}
