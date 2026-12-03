import AppKit
import SwiftUI

struct HourlyReviewPromptView: View {
  let review: HourlyReviewDraft
  let recentReviews: [HourlyReviewDraft]
  let projectSuggestions: [String]
  let onSelectReview: (HourlyReviewDraft) -> Void
  let onSave: (String, String, String, String, ResearchActivityType, Bool) -> Void
  let onSkip: () -> Void

  @State private var title: String
  @State private var summary: String
  @State private var notes: String
  @State private var project: String
  @State private var activityType: ResearchActivityType
  @State private var isCompleted: Bool

  init(
    review: HourlyReviewDraft,
    recentReviews: [HourlyReviewDraft] = [],
    projectSuggestions: [String],
    onSelectReview: @escaping (HourlyReviewDraft) -> Void = { _ in },
    onSave: @escaping (String, String, String, String, ResearchActivityType, Bool) -> Void,
    onSkip: @escaping () -> Void
  ) {
    self.review = review
    self.recentReviews = recentReviews
    self.projectSuggestions = projectSuggestions
    self.onSelectReview = onSelectReview
    self.onSave = onSave
    self.onSkip = onSkip
    _title = State(initialValue: review.displayTitle)
    _summary = State(initialValue: review.displaySummary)
    _notes = State(initialValue: review.notes)
    _project = State(initialValue: review.project)
    _activityType = State(initialValue: review.activityType)
    _isCompleted = State(initialValue: review.isCompleted)
  }

  var body: some View {
    HStack(spacing: 0) {
      historyRail
      Rectangle()
        .fill(Color.white.opacity(0.09))
        .frame(width: 1)
      editor
    }
    .frame(width: 780, height: 520)
    .background(HourlyReviewWindowSurface())
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .stroke(Color.white.opacity(0.16), lineWidth: 0.8))
  }

  private var historyRail: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Today")
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, 18)
        .padding(.top, 24)
        .padding(.bottom, 14)

      if recentReviews.isEmpty {
        Text("No earlier check-ins")
          .font(.system(size: 12, weight: .regular))
          .foregroundStyle(.tertiary)
          .padding(.horizontal, 18)
          .padding(.top, 8)
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(recentReviews) { item in
              Button {
                onSelectReview(item)
              } label: {
                historyRow(item)
              }
              .buttonStyle(.plain)
              Divider().padding(.leading, 42)
            }
          }
        }
      }
      Spacer(minLength: 0)
    }
    .frame(width: 228, alignment: .topLeading)
    .background {
      ZStack {
        Rectangle().fill(.ultraThinMaterial)
        LinearGradient(
          colors: [Color.white.opacity(0.08), Color.black.opacity(0.04)],
          startPoint: .topLeading,
          endPoint: .bottomTrailing)
      }
    }
  }

  private func historyRow(_ item: HourlyReviewDraft) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: statusSymbol(item.status))
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(statusColor(item.status))
        .frame(width: 14, height: 18)

      VStack(alignment: .leading, spacing: 3) {
        Text(item.displayTitle)
          .font(.system(size: 12.5, weight: .medium))
          .lineLimit(2)
        HStack(spacing: 5) {
          Text(item.periodEnd.formatted(date: .omitted, time: .shortened))
          if !item.project.isEmpty {
            Text(item.project).lineLimit(1)
          }
        }
        .font(.system(size: 10.5, weight: .regular))
        .foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 11)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background {
      if item.id == review.id {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .fill(
            LinearGradient(
              colors: [Color.accentColor.opacity(0.2), Color.accentColor.opacity(0.08)],
              startPoint: .topLeading,
              endPoint: .bottomTrailing))
          .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
              .stroke(Color.white.opacity(0.13), lineWidth: 0.7))
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
      }
    }
    .contentShape(Rectangle())
  }

  private var editor: some View {
    VStack(alignment: .leading, spacing: 18) {
      header
      Divider()
      candidate
      fields
      Spacer(minLength: 0)
      actions
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var header: some View {
    HStack(spacing: 12) {
      FlowingBlueOrb(size: 34)
      VStack(alignment: .leading, spacing: 2) {
        Text(editorTitle)
          .font(.system(size: 18, weight: .semibold))
        Text(periodLabel)
          .font(.system(size: 12.5, weight: .regular))
          .foregroundStyle(.secondary)
      }
      Spacer()
      Text("\(Int((review.confidence * 100).rounded()))%")
        .font(.system(size: 12, weight: .medium, design: .rounded))
        .foregroundStyle(.secondary)
    }
  }

  private var candidate: some View {
    VStack(alignment: .leading, spacing: 8) {
      TextField("Activity title", text: $title)
        .font(.system(size: 16, weight: .semibold))
        .textFieldStyle(.plain)
      TextField("Activity summary", text: $summary, axis: .vertical)
        .font(.system(size: 13, weight: .regular))
        .foregroundStyle(.secondary)
        .textFieldStyle(.plain)
        .lineLimit(2...3)
      ProgressView(value: review.confidence)
        .progressViewStyle(.linear)
        .tint(.accentColor)
      HStack(spacing: 6) {
        ForEach(HourlyReviewTagBuilder.tags(project: project, activityType: activityType), id: \.self) {
          tag in
          Text(tag)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 7)
            .frame(height: 21)
            .background(Color.accentColor.opacity(0.12), in: Capsule())
        }
        Spacer()
        Button { isCompleted.toggle() } label: {
          Image(systemName: isCompleted ? "checkmark.circle.fill" : "arrow.right.circle.fill")
            .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
        .help(isCompleted ? "Completed this hour" : "Continue next hour")
      }
    }
    .padding(15)
    .background(HourlyReviewGlassSurface(cornerRadius: 10))
    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  private var fields: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .top, spacing: 16) {
        projectField
        typeField
      }
      notesField
    }
  }

  private var projectField: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Project")
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(.secondary)
      TextField("Project or research direction", text: $project)
        .font(.system(size: 13, weight: .regular))
        .textFieldStyle(.plain)
        .padding(.horizontal, 10)
        .frame(height: 31)
        .background(HourlyReviewGlassSurface(cornerRadius: 7))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
      if !projectSuggestions.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            ForEach(projectSuggestions.prefix(6), id: \.self) { suggestion in
              Button(suggestion) { project = suggestion }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5, weight: .medium))
            }
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var typeField: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Type")
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(.secondary)
      Picker("Type", selection: $activityType) {
        ForEach(ResearchActivityType.allCases) { type in
          Text(type.title).tag(type)
        }
      }
      .labelsHidden()
      .frame(width: 142)
      .padding(.horizontal, 4)
      .frame(height: 31)
      .background(HourlyReviewGlassSurface(cornerRadius: 7))
      .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
  }

  private var notesField: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Notes")
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(.secondary)
      TextEditor(text: $notes)
        .font(.system(size: 13, weight: .regular))
        .lineSpacing(2)
        .scrollContentBackground(.hidden)
        .padding(8)
        .frame(height: 72)
        .background(HourlyReviewGlassSurface(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
  }

  private var actions: some View {
    HStack(spacing: 10) {
      Button(action: onSkip) {
        Text("Skip")
          .font(.system(size: 12.5, weight: .medium))
          .frame(minWidth: 72)
          .padding(.vertical, 7)
      }
      .buttonStyle(.plain)
      .background(HourlyReviewGlassSurface(cornerRadius: 16))
      .clipShape(Capsule())

      Spacer()

      Button {
        onSave(title, summary, notes, project, activityType, isCompleted)
      } label: {
        Text("Confirm")
          .font(.system(size: 12.5, weight: .semibold))
          .foregroundStyle(.white)
          .frame(minWidth: 92)
          .padding(.vertical, 7)
      }
      .buttonStyle(.plain)
      .background(
        LinearGradient(
          colors: [
            Color(red: 0.12, green: 0.58, blue: 1),
            Color(red: 0.01, green: 0.35, blue: 0.92),
          ],
          startPoint: .topLeading,
          endPoint: .bottomTrailing))
      .clipShape(Capsule())
      .overlay(Capsule().stroke(Color.white.opacity(0.3), lineWidth: 0.8))
      .shadow(color: Color.accentColor.opacity(0.28), radius: 8, y: 3)
      .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
  }

  private var periodLabel: String {
    let start = review.periodStart.formatted(date: .omitted, time: .shortened)
    let end = review.periodEnd.formatted(date: .omitted, time: .shortened)
    return "\(start)\u{2013}\(end)"
  }

  private var editorTitle: String {
    switch review.status {
    case .pending: return String(localized: "Review recent activity")
    case .confirmed: return String(localized: "Edit confirmed activity")
    case .skipped: return String(localized: "Review skipped activity")
    }
  }

  private func statusSymbol(_ status: HourlyReviewStatus) -> String {
    switch status {
    case .pending: return "clock"
    case .confirmed: return "checkmark.circle.fill"
    case .skipped: return "minus.circle"
    }
  }

  private func statusColor(_ status: HourlyReviewStatus) -> Color {
    switch status {
    case .pending: return .orange
    case .confirmed: return .green
    case .skipped: return .secondary
    }
  }
}

private struct HourlyReviewWindowSurface: View {
  var body: some View {
    ZStack {
      Rectangle().fill(.ultraThinMaterial)
      LinearGradient(
        colors: [
          Color.white.opacity(0.11),
          Color.white.opacity(0.025),
          Color.black.opacity(0.08),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing)
    }
  }
}

private struct HourlyReviewGlassSurface: View {
  let cornerRadius: CGFloat

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    shape
      .fill(.ultraThinMaterial)
      .overlay(
        shape.fill(
          LinearGradient(
            colors: [Color.white.opacity(0.12), Color.white.opacity(0.025)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing)))
      .overlay(shape.stroke(Color.white.opacity(0.14), lineWidth: 0.8))
      .shadow(color: .black.opacity(0.08), radius: 7, y: 3)
  }
}
