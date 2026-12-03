import AppKit
import SwiftUI

extension FocusOrbFunction {
  var color: Color {
    switch self {
    case .archive: return Color(red: 1, green: 0.28, blue: 0.62)
    case .record: return Color(red: 0.12, green: 0.58, blue: 1)
    case .plan: return Color(red: 0.31, green: 0.92, blue: 0.49)
    case .idea: return Color(red: 1, green: 0.84, blue: 0.20)
    }
  }
}

@MainActor
final class FocusOrbPanelController: NSObject, NSWindowDelegate {
  static let shared = FocusOrbPanelController()

  private static let savedOriginKey = "focusOrbDesktopPanelOrigin"
  private let desktopState = FocusOrbDesktopState()
  private var panel: FocusOrbDesktopPanel?

  override private init() {
    super.init()
    desktopState.presentationDidChange = { [weak self] presentation in
      self?.resizePanel(for: presentation, animated: false)
    }
  }

  func start() {
    let panel = ensurePanel()
    HourlyTaskJournalModel.shared.start()
    desktopState.model.refresh()
    panel.orderFrontRegardless()
  }

  func show(
    _ function: FocusOrbFunction,
    reviewID: Int64? = nil,
    main: Bool = false
  ) {
    let panel = ensurePanel()
    desktopState.present(function, reviewID: reviewID, main: main)
    panel.orderFrontRegardless()
  }

  func showRecordHour(start: Date) {
    show(.record)
    HourlyTaskJournalModel.shared.select(start)
  }

  func windowDidMove(_ notification: Notification) {
    guard let panel else { return }
    UserDefaults.standard.set(
      NSStringFromPoint(panel.frame.origin), forKey: Self.savedOriginKey)
  }

  private func ensurePanel() -> FocusOrbDesktopPanel {
    if let panel { return panel }

    let size = panelSize(for: nil)
    let panel = FocusOrbDesktopPanel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
      backing: .buffered,
      defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isFloatingPanel = true
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.canHide = false
    panel.isReleasedWhenClosed = false
    panel.isMovableByWindowBackground = true
    panel.acceptsMouseMovedEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.animationBehavior = .none
    panel.delegate = self
    panel.contentView = NSHostingView(rootView: FocusOrbDesktopRoot(state: desktopState))
    panel.setFrameOrigin(restoredOrigin(for: size))
    self.panel = panel
    return panel
  }

  private func resizePanel(for presentation: FocusOrbPresentation?, animated: Bool) {
    guard let panel else { return }
    let size = panelSize(for: presentation)
    var frame = NSRect(origin: panel.frame.origin, size: size)
    frame.origin = clampedOrigin(frame.origin, size: size)
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0
      panel.setFrame(frame, display: true, animate: false)
    }
  }

  private func panelSize(for presentation: FocusOrbPresentation?) -> NSSize {
    switch presentation {
    case nil:
      return NSSize(width: 280, height: 96)
    case .compact(.archive):
      return NSSize(width: 410, height: 106)
    case .compact(.record):
      return NSSize(width: 410, height: 326)
    case .compact(.plan):
      return NSSize(width: 410, height: 204)
    case .compact(.idea):
      return NSSize(width: 410, height: 170)
    case .main(.record):
      return NSSize(width: 760, height: 438)
    case .main:
      return NSSize(width: 760, height: 438)
    }
  }

  private func restoredOrigin(for size: NSSize) -> NSPoint {
    if let value = UserDefaults.standard.string(forKey: Self.savedOriginKey) {
      return clampedOrigin(NSPointFromString(value), size: size)
    }
    guard let screen = NSScreen.main else { return NSPoint(x: 18, y: 18) }
    return NSPoint(x: screen.visibleFrame.minX + 18, y: screen.visibleFrame.minY + 18)
  }

  private func clampedOrigin(_ origin: NSPoint, size: NSSize) -> NSPoint {
    let candidate = NSRect(origin: origin, size: size)
    let screen = NSScreen.screens.first { $0.visibleFrame.intersects(candidate) } ?? NSScreen.main
    guard let visible = screen?.visibleFrame else { return origin }
    return NSPoint(
      x: min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8),
      y: min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8))
  }
}

@MainActor
private final class FocusOrbDesktopState: ObservableObject {
  let model = FocusOrbPanelModel()
  @Published var presentation: FocusOrbPresentation? {
    didSet {
      if let presentation { lastOpenedPresentation = presentation }
      presentationDidChange?(presentation)
    }
  }
  @Published private(set) var lastOpenedPresentation: FocusOrbPresentation?
  @Published var initialURL = ""
  var presentationDidChange: ((FocusOrbPresentation?) -> Void)?

  func present(_ function: FocusOrbFunction, reviewID: Int64?, main: Bool) {
    model.refresh()
    initialURL = ""
    presentation = main ? .main(function) : .compact(function)
    if function == .record { model.prepareRecord(reviewID: reviewID) }
  }
}

private final class FocusOrbDesktopPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

private struct FocusOrbDesktopRoot: View {
  @ObservedObject var state: FocusOrbDesktopState

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      Color.clear
        .contentShape(Rectangle())
        .onTapGesture { state.presentation = nil }
      FocusOrbLauncher(
        model: state.model,
        presentation: $state.presentation,
        initialURL: state.initialURL,
        lastOpenedPresentation: state.lastOpenedPresentation)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    .transaction { transaction in
      transaction.animation = nil
      transaction.disablesAnimations = true
    }
  }
}

@MainActor
final class FocusOrbPanelModel: ObservableObject {
  @Published private(set) var links: [ImportantLinkItem] = []
  @Published private(set) var reviews: [HourlyReviewDraft] = []
  @Published private(set) var todayTaskTimes: [DailyTaskTimeSummary] = []
  @Published private(set) var todayMarkers: [FocusOrbTimelineMarker] = []
  @Published private(set) var planEntries: [FocusOrbEntry] = []
  @Published private(set) var ideaEntries: [FocusOrbEntry] = []
  @Published private(set) var activeReview: HourlyReviewDraft?
  @Published private(set) var carryoverReviews: [HourlyReviewDraft] = []
  @Published private(set) var isSaving = false
  @Published private(set) var saveCelebrations: [FocusOrbFunction: Int] = [:]
  @Published private(set) var message: String?

  func refresh() {
    Task {
      let calendar = Calendar.current
      let start = calendar.startOfDay(for: Date())
      let end = calendar.date(byAdding: .day, value: 1, to: start) ?? Date()
      let snapshot = await Task.detached(priority: .userInitiated) {
        (
          StorageManager.shared.fetchImportantLinks(limit: 40),
          StorageManager.shared.fetchHourlyReviews(periodStart: start, periodEnd: end),
          StorageManager.shared.fetchFocusOrbEntries(kind: .plan),
          StorageManager.shared.fetchFocusOrbEntries(kind: .idea)
        )
      }.value
      links = snapshot.0
      reviews = snapshot.1
      todayMarkers = FocusOrbTimelineMarkerBuilder.build(
        links: snapshot.0.map {
          FocusOrbTimelineLink(id: $0.id, title: $0.displayTitle, createdAt: $0.createdAt)
        },
        entries: snapshot.2 + snapshot.3,
        dayStart: start,
        dayEnd: end)
      planEntries = snapshot.2
      ideaEntries = snapshot.3
    }
  }

  func prepareRecord(reviewID: Int64? = nil) {
    guard let reviewID else {
      HourlyTaskJournalModel.shared.openCurrentHour()
      return
    }
    Task {
      let snapshot = await Task.detached(priority: .userInitiated) {
        let review: HourlyReviewDraft?
        review = StorageManager.shared.fetchHourlyReview(id: reviewID)
        let carryovers = review.map {
          StorageManager.shared.fetchUnfinishedHourlyReviews(before: $0.periodStart)
        } ?? []
        return (review, carryovers)
      }.value
      activeReview = snapshot.0
      if let review = snapshot.0 { HourlyTaskJournalModel.shared.select(review.periodStart) }
      carryoverReviews = snapshot.1
      refresh()
    }
  }

  func archive(url rawURL: String, field: String, note: String, tags: [String]) {
    guard let url = ImportantLinkURLNormalizer.normalize(rawURL), !isSaving else {
      message = "Copy a valid link first."
      return
    }
    isSaving = true
    message = nil
    Task {
      let fetched = await ImportantLinkContentFetcher.fetch(from: url)
      let resolvedTags = tags.isEmpty
        ? ArchiveTagSuggester.suggestions(
          field: "",
          note: "\(fetched.title) \(fetched.excerpt)",
          url: url.absoluteString)
        : tags
      let stored = await Task.detached(priority: .utility) {
        StorageManager.shared.upsertImportantLink(
          url: url,
          title: fetched.title,
          field: field,
          tags: resolvedTags,
          note: note,
          contentExcerpt: fetched.excerpt)
      }.value
      isSaving = false
      message = stored == nil ? "Could not save this link." : "Saved."
      if stored != nil { saveCelebrations[.archive, default: 0] += 1 }
      refresh()
    }
  }

  func confirmRecord(
    title: String,
    project: String,
    type: ResearchActivityType,
    note: String,
    isCompleted: Bool,
    carriedFromReviewIDs: [Int64]
  ) {
    guard let review = activeReview, !isSaving else { return }
    isSaving = true
    Task {
      let saved = await Task.detached(priority: .utility) {
        StorageManager.shared.confirmHourlyReview(
          id: review.id,
          title: HourlyReviewTextLimiter.limit(title, maxWords: 10),
          summary: HourlyReviewTextLimiter.limit(title, maxWords: 10),
          notes: note,
          project: project,
          activityType: type,
          isCompleted: isCompleted,
          carriedFromReviewIDs: carriedFromReviewIDs)
      }.value
      let updated = await Task.detached(priority: .userInitiated) {
        StorageManager.shared.fetchHourlyReview(id: review.id)
      }.value
      activeReview = updated
      if let updated {
        carryoverReviews = await Task.detached(priority: .userInitiated) {
          StorageManager.shared.fetchUnfinishedHourlyReviews(before: updated.periodStart)
        }.value
      }
      isSaving = false
      message = saved ? "Recorded." : "Could not save this hour."
      if saved { saveCelebrations[.record, default: 0] += 1 }
      refresh()
    }
  }

  func saveEntry(kind: FocusOrbFunction, field: String, note: String, remindAt: Date? = nil) {
    guard kind == .plan || kind == .idea, !isSaving else { return }
    guard !field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return }
    isSaving = true
    Task {
      let saved = await Task.detached(priority: .utility) {
        let storedReminder = remindAt ?? (kind == .plan
          ? Date().addingTimeInterval(24 * 60 * 60)
          : nil)
        return StorageManager.shared.saveFocusOrbEntry(
          kind: kind, field: field, note: note, remindAt: storedReminder)
      }.value
      if let saved, kind == .plan {
        await NotificationService.shared.scheduleFocusOrbReminders(
          for: saved,
          explicitDeadline: remindAt != nil)
      }
      isSaving = false
      message = saved == nil ? "Could not save this item." : "Queued."
      if saved != nil { saveCelebrations[kind, default: 0] += 1 }
      refresh()
    }
  }

  func toggleDone(_ entry: FocusOrbEntry) {
    Task {
      _ = await Task.detached(priority: .utility) {
        StorageManager.shared.setFocusOrbEntryDone(
          id: entry.id, done: entry.status != .done)
      }.value
      if entry.status != .done {
        NotificationService.shared.cancelFocusOrbReminders(entryID: entry.id)
      }
      refresh()
    }
  }
}

struct FocusOrbLauncher: View {
  @ObservedObject var model: FocusOrbPanelModel
  @Binding var presentation: FocusOrbPresentation?
  let initialURL: String
  let lastOpenedPresentation: FocusOrbPresentation?

  @State private var hoveredFunction: FocusOrbFunction?
  @State private var interaction = FocusOrbInteraction()
  @State private var collapseTask: Task<Void, Never>?
  @State private var hoverTask: Task<Void, Never>?
  @State private var isPressingOrb = false
  @State private var pressedSelection: FocusOrbPresentation?

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      if let presentation {
        Group {
          switch presentation {
          case .compact(let function):
            FocusOrbCompactPanel(
              function: function,
              model: model,
              initialURL: initialURL)
          case .main(let function):
            FocusOrbMainPanel(
              selected: function,
              model: model,
              initialURL: initialURL,
              onSelect: {
                self.presentation = .main($0)
                prepare($0)
              })
          }
        }
        .padding(.leading, 10)
        .background(.regularMaterial, in: panelShape)
        .clipShape(
          panelShape)
        .overlay(
          panelShape
            .stroke(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 22, y: 10)
        .fixedSize()
        // Short Archive bubbles center their entire body on the orb.
        .offset(x: 61, y: FocusOrbPanelLayout.verticalOffset(for: presentation))
        .transition(.opacity)
        .transaction { transaction in
          transaction.animation = nil
          transaction.disablesAnimations = true
        }
        .zIndex(40)
        .onHover { pointer(.panel, inside: $0) }
      }

      HStack(alignment: .bottom, spacing: 7) {
        VStack(spacing: 2) {
          FocusOrbSurface(selected: selectedOrbFunction)
            .frame(width: 46, height: 46)
            .contentShape(Circle())
            .onContinuousHover { phase in
              switch phase {
              case .active(let location):
                pointer(.orb, inside: true)
                let function = function(at: location, size: 46)
                guard hoveredFunction != function else { return }
                hoveredFunction = function
                let target = interaction.hover(function, current: presentation, previous: lastOpenedPresentation)
                if presentation != target {
                  presentation = target
                  prepare(target.function)
                }
                scheduleHover()
              case .ended:
                hoverTask?.cancel()
                hoveredFunction = nil
                pointer(.orb, inside: false)
              }
            }
            .gesture(
              SpatialTapGesture(count: 2)
                .exclusively(before: SpatialTapGesture(count: 1))
                .onEnded { tap in
                  let target: FocusOrbPresentation
                  switch tap {
                  case .first(let event):
                    target = interaction.doubleClick(function(at: event.location, size: 46),
                      current: presentation, previous: lastOpenedPresentation)
                  case .second(let event):
                    target = pressedSelection ?? interaction.click(function(at: event.location, size: 46),
                      current: presentation, previous: lastOpenedPresentation)
                  }
                  guard presentation != target else { return }
                  presentation = target
                  prepare(target.function)
                })
            .simultaneousGesture(
              DragGesture(minimumDistance: 0)
                .onChanged { event in
                  guard !isPressingOrb else { return }
                  isPressingOrb = true
                  // Lock on mouse-down, before single/double-click arbitration.
                  hoverTask?.cancel()
                  pressedSelection = interaction.showsColorRegions || presentation == nil
                    ? interaction.click(function(at: event.startLocation, size: 46),
                        current: presentation, previous: lastOpenedPresentation)
                    : presentation
                  if interaction.showsColorRegions, presentation?.function != .record {
                    if let target = pressedSelection, presentation != target {
                      presentation = target; prepare(target.function)
                    }
                  }
                  interaction.beginPress()
                }
                .onEnded { _ in isPressingOrb = false })
            .accessibilityLabel(selectedOrbFunction?.title ?? "Focus orb")
            .help("停留预选，点击锁定后移入面板；返回光球重新选择，双击切换大小")

          Button(action: advanceRecordPresentation) {
            Image(systemName: "arrow.up")
              .font(.system(size: 10, weight: .bold))
              .foregroundStyle(.primary.opacity(0.82))
              .frame(width: 28, height: 20)
              .background(.regularMaterial, in: Capsule())
              .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.7))
              .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
          }
          .buttonStyle(.plain)
          .help("Record this hour")
          .onHover { pointer(.record, inside: $0) }
        }

        if presentation == nil {
          TimelineView(.periodic(from: .now, by: 1)) { context in
            OrbClockStrip(countdown: countdownText(at: context.date), date: context.date)
          }
          .fixedSize(horizontal: true, vertical: false)
          .layoutPriority(1)
          .transition(.opacity)
        }
      }
      .padding(.leading, 17)
      .padding(.bottom, 20)
      .zIndex(50)
    }
    .onDisappear { collapseTask?.cancel(); hoverTask?.cancel() }
  }

  private func scheduleHover() {
    hoverTask?.cancel()
    hoverTask = Task { @MainActor in
      do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
      guard let target = interaction.settledHover(current: presentation), target != presentation else { return }
      presentation = target
      prepare(target.function)
    }
  }

  private func pointer(_ region: FocusOrbInteraction.Region, inside: Bool) {
    if region == .panel && inside { hoverTask?.cancel() }
    interaction.pointer(region, inside: inside)
    collapseTask?.cancel()
    guard interaction.closeAt != nil, presentation != nil else { return }
    collapseTask = Task { @MainActor in
      do { try await Task.sleep(for: .seconds(1)) } catch { return }
      guard interaction.shouldClose() else { return }
      presentation = nil
    }
  }

  private var panelShape: ImportantLinkBubbleShape {
    ImportantLinkBubbleShape(pointerOffsetFromBottom: pointerOffsetFromBottom)
  }

  private var pointerOffsetFromBottom: CGFloat? {
    FocusOrbPanelLayout.pointerOffset(for: presentation)
  }

  private var selectedOrbFunction: FocusOrbFunction? {
    if interaction.showsColorRegions { return nil }
    // The displayed color follows live orb selection and stays while editing.
    guard presentation?.function != .record else { return nil }
    return presentation?.function ?? hoveredFunction
  }

  private func advanceRecordPresentation() {
    switch presentation {
    case .compact(.record):
      presentation = .main(.record)
    case .main(.record):
      presentation = .compact(.record)
    default:
      presentation = .compact(.record)
    }
    prepare(.record)
  }

  private func prepare(_ function: FocusOrbFunction) {
    model.refresh()
    if function == .record { model.prepareRecord() }
  }

  private func function(at location: CGPoint, size: CGFloat) -> FocusOrbFunction {
    FocusOrbPalette.function(at: CGPoint(x: location.x / size, y: location.y / size))
  }

  private func countdownText(at date: Date) -> String {
    let calendar = Calendar.current
    let nextHour = calendar.date(byAdding: .hour, value: 1, to: calendar.dateInterval(of: .hour, for: date)?.start ?? date) ?? date
    let remaining = max(0, Int(nextHour.timeIntervalSince(date)))
    return String(format: "%02d:%02d", remaining / 60, remaining % 60)
  }
}


private struct FocusOrbCompactPanel: View {
  let function: FocusOrbFunction
  @ObservedObject var model: FocusOrbPanelModel
  let initialURL: String

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if function != .archive {
        FocusOrbPanelHeader(function: function)
      }
      compactContent
    }
    .frame(width: 292, alignment: .leading)
    .padding(.horizontal, 14)
    .padding(.vertical, FocusOrbPanelLayout.compactVerticalPadding)
  }

  @ViewBuilder
  private var compactContent: some View {
    switch function {
    case .archive:
      FocusOrbArchiveQuickForm(model: model, initialURL: initialURL)
        .id(initialURL)
    case .record:
      HourlyTaskProgressView()
    case .plan:
      FocusOrbEntryForm(function: .plan, model: model)
    case .idea:
      FocusOrbEntryForm(function: .idea, model: model)
    }
  }
}

private struct FocusOrbMainPanel: View {
  let selected: FocusOrbFunction
  @ObservedObject var model: FocusOrbPanelModel
  let initialURL: String
  let onSelect: (FocusOrbFunction) -> Void

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        ForEach(FocusOrbFunction.allCases) { function in
          Button { onSelect(function) } label: {
            HStack(spacing: 6) {
              Circle().fill(function.color).frame(width: 8, height: 8)
              Text(function.title)
                .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(selected == function ? .primary : .secondary)
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(
              selected == function ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.clear),
              in: Capsule())
          }
          .buttonStyle(.plain)
        }
        Spacer()
      }
      .padding(12)
      Divider().opacity(0.45)

      if selected == .record {
        recordDashboard
      } else {
        standardContent
      }
    }
    .frame(
      width: 670,
      height: 400)
  }

  private var recordDashboard: some View {
    HStack(alignment: .top, spacing: 12) {
      VStack(alignment: .leading, spacing: 8) {
        FocusOrbPanelHeader(function: .record)
        HourlyTaskProgressView()
      }
      .frame(width: 260, alignment: .topLeading)

      Divider().opacity(0.45)

      HourlyTaskBoardView()
        .frame(width: 350, height: 318, alignment: .topLeading)
    }
    .padding(12)
  }

  private var standardContent: some View {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 8) {
          if selected != .archive {
            FocusOrbPanelHeader(function: selected)
          }
          form
        }
        .frame(width: 260, alignment: .topLeading)

        Divider().opacity(0.45)
        recentList
          .frame(width: 260, height: 220, alignment: .topLeading)
      }
      .padding(12)
  }

  @ViewBuilder
  private var form: some View {
    switch selected {
    case .archive: FocusOrbArchiveQuickForm(model: model, initialURL: initialURL).id(initialURL)
    case .record: HourlyTaskProgressView()
    case .plan: FocusOrbEntryForm(function: .plan, model: model)
    case .idea: FocusOrbEntryForm(function: .idea, model: model)
    }
  }

  @ViewBuilder
  private var recentList: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        switch selected {
        case .archive:
          ForEach(model.links) { link in
            FocusOrbArchiveRow(link: link)
          }
        case .record:
          ForEach(model.reviews) { review in
            FocusOrbRecentRow(
              field: review.project.isEmpty ? review.displayTitle : review.project,
              note: review.notes.isEmpty ? review.displaySummary : review.notes,
              color: selected.color)
          }
        case .plan:
          ForEach(model.planEntries) { entry in entryRow(entry) }
        case .idea:
          ForEach(model.ideaEntries) { entry in entryRow(entry) }
        }
      }
    }
  }

  private func entryRow(_ entry: FocusOrbEntry) -> some View {
    Button { model.toggleDone(entry) } label: {
      FocusOrbRecentRow(
        field: entry.field,
        note: entry.note,
        color: selected.color,
        isDone: entry.status == .done)
    }
    .buttonStyle(.plain)
  }
}

private struct FocusOrbTodayTimeBars: View {
  let items: [DailyTaskTimeSummary]
  let markers: [FocusOrbTimelineMarker]

  private var calendar: Calendar { .current }
  private var dayStart: Date { calendar.startOfDay(for: Date()) }
  private var dayEnd: Date {
    calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
  }
  private var totalSeconds: TimeInterval { items.reduce(0) { $0 + $1.totalSeconds } }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text("Today")
          .font(.system(size: 14, weight: .semibold))
        Spacer()
        Text(durationLabel(totalSeconds))
          .font(.system(size: 11.5, weight: .semibold, design: .rounded))
          .foregroundStyle(FocusOrbFunction.record.color)
      }

      axis
      markerTrack

      if items.isEmpty {
        VStack(spacing: 7) {
          Image(systemName: "chart.bar.xaxis")
            .font(.system(size: 18, weight: .medium))
          Text("Confirmed hours appear here")
            .font(.system(size: 11.5, weight: .medium))
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: 12) {
            ForEach(Array(items.prefix(8).enumerated()), id: \.element.id) { index, item in
              row(item, index: index)
            }
          }
          .padding(.vertical, 2)
        }
      }
    }
  }

  private var markerTrack: some View {
    HStack(spacing: 8) {
      Color.clear.frame(width: 92, height: 12)
      GeometryReader { geometry in
        ForEach(markers) { marker in
          Circle()
            .fill(marker.kind.color)
            .frame(width: 7, height: 7)
            .shadow(color: marker.kind.color.opacity(0.45), radius: 4)
            .offset(x: geometry.size.width * fraction(marker.timestamp) - 3.5, y: 2)
            .help(marker.title)
        }
      }
      .frame(height: 12)
      Color.clear.frame(width: 38, height: 1)
    }
  }

  private var axis: some View {
    HStack(spacing: 8) {
      Color.clear.frame(width: 92, height: 1)
      HStack {
        Text("00")
        Spacer()
        Text("06")
        Spacer()
        Text("12")
        Spacer()
        Text("18")
        Spacer()
        Text("24")
      }
      .font(.system(size: 8.5, weight: .medium, design: .monospaced))
      .foregroundStyle(.tertiary)
      Color.clear.frame(width: 38, height: 1)
    }
  }

  private func row(_ item: DailyTaskTimeSummary, index: Int) -> some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Text(item.project.isEmpty ? item.title : item.project)
          .font(.system(size: 10.5, weight: .semibold))
          .lineLimit(1)
        if !item.project.isEmpty, item.title != item.project {
          Text(item.title)
            .font(.system(size: 8.5, weight: .regular))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
      .frame(width: 92, alignment: .leading)

      GeometryReader { geometry in
        ZStack(alignment: .leading) {
          Capsule().fill(Color.primary.opacity(0.07))
          ForEach(item.segments) { segment in
            let startFraction = fraction(segment.start)
            let endFraction = fraction(segment.end)
            Capsule()
              .fill(FocusOrbFunction.record.color.opacity(max(0.5, 0.92 - Double(index) * 0.08)))
              .frame(width: max(3, geometry.size.width * (endFraction - startFraction)))
              .offset(x: geometry.size.width * startFraction)
          }
        }
      }
      .frame(height: 12)

      Text(durationLabel(item.totalSeconds))
        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
        .foregroundStyle(.secondary)
        .frame(width: 38, alignment: .trailing)
    }
    .frame(height: 34)
  }

  private func fraction(_ date: Date) -> CGFloat {
    let duration = max(1, dayEnd.timeIntervalSince(dayStart))
    return CGFloat(min(1, max(0, date.timeIntervalSince(dayStart) / duration)))
  }

  private func durationLabel(_ seconds: TimeInterval) -> String {
    let minutes = max(0, Int((seconds / 60).rounded()))
    if minutes < 60 { return "\(minutes)m" }
    let hours = minutes / 60
    let remainder = minutes % 60
    return remainder == 0 ? "\(hours)h" : "\(hours)h \(remainder)m"
  }
}

private struct FocusOrbPanelHeader: View {
  let function: FocusOrbFunction
  var body: some View {
    HStack(spacing: 8) {
      Circle().fill(function.color).frame(width: 9, height: 9)
      Text(function.title)
        .font(.system(size: 13, weight: .semibold))
      Spacer()
    }
  }
}

private struct FocusOrbArchiveQuickForm: View {
  @ObservedObject var model: FocusOrbPanelModel
  let initialURL: String
  @State private var url: String

  init(model: FocusOrbPanelModel, initialURL: String) {
    self.model = model
    self.initialURL = initialURL
    _url = State(initialValue: ArchiveInputPolicy.initialText(fromClipboard: initialURL))
  }

  var body: some View {
    HStack(alignment: .center, spacing: 7) {
      FocusOrbPasteableField(prompt: "Paste a link", text: $url)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
      FocusOrbArrowButton(
        color: .archive,
        successTrigger: model.saveCelebrations[.archive, default: 0],
        isLoading: model.isSaving,
        isDisabled: model.isSaving,
        accessibilityLabel: "Archive link",
        action: submit)
    }
    .frame(height: FocusOrbPanelLayout.archiveInputHeight, alignment: .center)
  }

  private func submit() {
    let value = url
    model.archive(url: value, field: "", note: "", tags: [])
    if ImportantLinkURLNormalizer.normalize(value) != nil { url = "" }
  }
}

private struct FocusOrbRecordForm: View {
  @ObservedObject var model: FocusOrbPanelModel
  @State private var title = ""
  @State private var project = ""
  @State private var type: ResearchActivityType = .other
  @State private var note = ""
  @State private var isCompleted = true
  @State private var selectedCarryoverIDs = Set<Int64>()

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        if let review = model.activeReview {
          Text(Self.periodFormatter.string(from: review.periodStart, to: review.periodEnd))
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(.secondary)
        }
        Spacer()
        Button { isCompleted.toggle() } label: {
          Image(systemName: isCompleted ? "checkmark.circle.fill" : "arrow.right.circle.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(FocusOrbFunction.record.color)
        }
        .buttonStyle(.plain)
        .help(isCompleted ? "Completed this hour" : "Continue next hour")
      }

      FocusOrbGlassField("10-word summary", text: $title)

      HStack(spacing: 7) {
        FocusOrbGlassField("Project", text: $project)
        Picker("Type", selection: $type) {
          ForEach(ResearchActivityType.allCases) { type in Text(type.title).tag(type) }
        }
        .labelsHidden()
        .controlSize(.small)
        .frame(width: 112, height: 32)
      }

      if !generatedTags.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 5) {
            ForEach(generatedTags, id: \.self) { tag in
              Text(tag)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(FocusOrbFunction.record.color)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(FocusOrbFunction.record.color.opacity(0.12), in: Capsule())
            }
          }
        }
      }

      if !model.carryoverReviews.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 5) {
            ForEach(model.carryoverReviews.prefix(4)) { review in
              let isSelected = selectedCarryoverIDs.contains(review.id)
              Button { toggleCarryover(review) } label: {
                HStack(spacing: 4) {
                  Image(systemName: "arrow.turn.down.right")
                  Text(review.displayTitle).lineLimit(1)
                }
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(isSelected ? Color.white : FocusOrbFunction.record.color)
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(
                  isSelected
                    ? FocusOrbFunction.record.color
                    : FocusOrbFunction.record.color.opacity(0.1),
                  in: Capsule())
              }
              .buttonStyle(.plain)
              .help("Continue from the previous hour")
            }
          }
        }
      }

      HStack(spacing: 7) {
        FocusOrbGlassEditor("Note", text: $note, height: 44)
        FocusOrbArrowButton(
          color: .record,
          successTrigger: model.saveCelebrations[.record, default: 0],
          isLoading: model.isSaving,
          isDisabled: model.isSaving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          accessibilityLabel: "Confirm"
        ) {
          model.confirmRecord(
            title: title,
            project: project,
            type: type,
            note: note,
            isCompleted: isCompleted,
            carriedFromReviewIDs: Array(selectedCarryoverIDs).sorted())
        }
      }
    }
    .onAppear(perform: applyReview)
    .onChange(of: model.activeReview?.id) { _, _ in applyReview() }
  }

  private func applyReview() {
    guard let review = model.activeReview else { return }
    title = HourlyReviewTextLimiter.limit(review.displayTitle, maxWords: 10)
    project = review.project
    type = review.activityType
    note = review.notes.isEmpty ? review.displaySummary : review.notes
    isCompleted = review.isCompleted
    selectedCarryoverIDs = Set(review.carriedFromReviewIDs)
  }

  private var generatedTags: [String] {
    HourlyReviewTagBuilder.tags(project: project, activityType: type)
  }

  private func toggleCarryover(_ review: HourlyReviewDraft) {
    if selectedCarryoverIDs.remove(review.id) != nil { return }
    selectedCarryoverIDs.insert(review.id)
    title = HourlyReviewTextLimiter.limit(review.displayTitle, maxWords: 10)
    project = review.project
    type = review.activityType
    note = review.notes.isEmpty ? review.displaySummary : review.notes
    isCompleted = false
  }

  private static let periodFormatter: DateIntervalFormatter = {
    let formatter = DateIntervalFormatter()
    formatter.dateStyle = .none
    formatter.timeStyle = .short
    return formatter
  }()
}

private struct FocusOrbRecordDeck: View {
  @ObservedObject var model: FocusOrbPanelModel

  private var previousReviews: [HourlyReviewDraft] {
    let activeID = model.activeReview?.id
    return model.reviews.filter { $0.id != activeID }.prefix(2).map { $0 }
  }

  var body: some View {
    VStack(spacing: -9) {
      FocusOrbRecordForm(model: model)
        .padding(9)
        .frame(width: 290)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(Color.white.opacity(0.14), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.16), radius: 10, y: 5)
        .zIndex(3)

      ForEach(Array(previousReviews.enumerated()), id: \.element.id) { index, review in
        FocusOrbRecordPreview(review: review)
          .frame(width: 280, height: 58)
          .scaleEffect(1 - CGFloat(index + 1) * 0.025, anchor: .top)
          .opacity(0.82 - Double(index) * 0.14)
          .zIndex(Double(2 - index))
      }
    }
  }
}

private struct FocusOrbRecordPreview: View {
  let review: HourlyReviewDraft

  var body: some View {
    HStack(alignment: .top, spacing: 9) {
      Circle().fill(FocusOrbFunction.record.color.opacity(0.7))
        .frame(width: 7, height: 7)
        .padding(.top, 4)
      VStack(alignment: .leading, spacing: 3) {
        Text(review.project.isEmpty ? review.displayTitle : review.project)
          .font(.system(size: 11.5, weight: .semibold))
          .lineLimit(1)
        Text(review.notes.isEmpty ? review.displaySummary : review.notes)
          .font(.system(size: 10.5))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer()
    }
    .padding(.horizontal, 12)
    .padding(.top, 10)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .stroke(Color.white.opacity(0.12), lineWidth: 0.7))
  }
}

private struct FocusOrbEntryForm: View {
  let function: FocusOrbFunction
  @ObservedObject var model: FocusOrbPanelModel
  @State private var field = ""
  @State private var note = ""
  @State private var remindAt = Date().addingTimeInterval(24 * 60 * 60)
  @State private var hasDeadline = false

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      FocusOrbGlassField(function == .plan ? "灵感记 / project or thread" : "Field", text: $field)
      HStack(spacing: 7) {
        FocusOrbGlassEditor("Note", text: $note, height: 50)
        FocusOrbArrowButton(
          color: function,
          successTrigger: model.saveCelebrations[function, default: 0],
          isLoading: model.isSaving,
          isDisabled: model.isSaving,
          accessibilityLabel: "Queue"
        ) {
          model.saveEntry(
            kind: function,
            field: field,
            note: note,
            remindAt: function == .plan && hasDeadline ? remindAt : nil)
          field = ""
          note = ""
        }
      }
      if function == .plan {
        Toggle("Specific deadline", isOn: $hasDeadline)
          .font(.system(size: 11.5, weight: .medium))
        if hasDeadline {
          DatePicker("Deadline", selection: $remindAt, displayedComponents: [.date, .hourAndMinute])
            .font(.system(size: 11.5, weight: .medium))
            .datePickerStyle(.compact)
        } else {
          Text("Reminders: +1d · +2d · +5d · +10d")
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
        }
      }
    }
  }
}

private struct FocusOrbGlassField: View {
  let prompt: String
  @Binding var text: String
  init(_ prompt: String, text: Binding<String>) { self.prompt = prompt; _text = text }
  var body: some View {
    TextField(prompt, text: $text)
      .font(.system(size: 12.5, weight: .regular))
      .textFieldStyle(.plain)
      .padding(.horizontal, 10)
      .frame(height: 32)
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
  }
}

private struct FocusOrbGlassEditor: View {
  let prompt: String
  @Binding var text: String
  let height: CGFloat
  init(_ prompt: String, text: Binding<String>, height: CGFloat) {
    self.prompt = prompt; _text = text; self.height = height
  }
  var body: some View {
    ZStack(alignment: .topLeading) {
      TextEditor(text: $text)
        .font(.system(size: 12.5, weight: .regular))
        .scrollContentBackground(.hidden)
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
      if text.isEmpty {
        Text(prompt).font(.system(size: 12.5)).foregroundStyle(.tertiary)
          .padding(.horizontal, 10).padding(.vertical, 8).allowsHitTesting(false)
      }
    }
    .frame(height: height)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
  }
}

private struct FocusOrbArrowButton: View {
  let color: FocusOrbFunction
  let successTrigger: Int
  let isLoading: Bool
  let isDisabled: Bool
  let accessibilityLabel: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Group {
        if isLoading {
          ProgressView().controlSize(.small).tint(.white)
        } else {
          Image(systemName: "arrow.up")
            .font(.system(size: 11, weight: .bold))
        }
      }
      .foregroundStyle(.white)
      .frame(width: 32, height: 32)
      .background(color.color, in: Circle())
      .overlay(Circle().stroke(Color.white.opacity(0.26), lineWidth: 0.7))
    }
    .buttonStyle(.plain)
    .disabled(isDisabled)
    .accessibilityLabel(accessibilityLabel)
    .help(accessibilityLabel)
    .saveCelebration(trigger: successTrigger, color: color.color)
  }
}

private struct FocusOrbRecentRow: View {
  let field: String
  let note: String
  let color: Color
  var isDone = false
  var body: some View {
    HStack(alignment: .top, spacing: 9) {
      Circle().fill(color.opacity(isDone ? 0.35 : 0.9)).frame(width: 7, height: 7).padding(.top, 5)
      VStack(alignment: .leading, spacing: 3) {
        Text(field.isEmpty ? "Untitled" : field)
          .font(.system(size: 12, weight: .semibold)).lineLimit(2)
        if !note.isEmpty {
          Text(note).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
        }
      }.opacity(isDone ? 0.45 : 1)
      Spacer()
    }
    .padding(.vertical, 10)
    .overlay(alignment: .bottom) { Divider().opacity(0.35) }
  }
}

private struct FocusOrbArchiveRow: View {
  let link: ImportantLinkItem

  private var detail: String {
    if !link.contentExcerpt.isEmpty { return link.contentExcerpt }
    if !link.note.isEmpty { return link.note }
    return link.normalizedURL
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(link.displayTitle)
        .font(.system(size: 12, weight: .semibold))
        .lineLimit(2)
      HStack(spacing: 6) {
        Text(link.host)
        if !link.tags.isEmpty {
          Text(link.tags.prefix(2).joined(separator: "  "))
        }
      }
      .font(.system(size: 9.5, weight: .medium))
      .foregroundStyle(FocusOrbFunction.archive.color.opacity(0.9))
      .lineLimit(1)
      Text(detail)
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
        .lineLimit(4)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 9)
    .overlay(alignment: .bottom) { Divider().opacity(0.35) }
  }
}
