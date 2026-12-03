import AppKit
import SwiftUI

private extension Notification.Name {
  static let previewItemSaved = Notification.Name("dayflowPreviewItemSaved")
}

private struct PreviewSavedItem: Codable {
  let field: String
  let note: String
}

private enum PreviewItemStore {
  static var url: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("DayflowResearchPreview/saved-items.json")
  }

  static func load() throws -> [String: [PreviewSavedItem]] {
    guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
    return try JSONDecoder().decode([String: [PreviewSavedItem]].self, from: Data(contentsOf: url))
  }

  static func save(_ item: PreviewSavedItem, kind: FocusOrbFunction) throws {
    var entries = try load()
    entries[kind.rawValue, default: []].insert(item, at: 0)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(entries).write(to: url, options: .atomic)
  }
}

@main
struct DayflowResearchPreviewApp {
  static func main() {
    let app = NSApplication.shared
    let delegate = PreviewAppDelegate()
    app.setActivationPolicy(.regular)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}

@MainActor
private final class PreviewAppDelegate: NSObject, NSApplicationDelegate {
  private var window: PreviewFloatingPanel?

  func applicationDidFinishLaunching(_ notification: Notification) {
    for application in NSRunningApplication.runningApplications(withBundleIdentifier: "ai.open.dayflow.research-preview")
      where application.processIdentifier != ProcessInfo.processInfo.processIdentifier {
      application.terminate()
    }
    HourlyTaskJournalModel.shared.start()
    let initialSize = panelSize(for: nil)
    let window = PreviewFloatingPanel(
      contentRect: NSRect(origin: .zero, size: initialSize),
      styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
      backing: .buffered,
      defer: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.isFloatingPanel = true
    window.level = .floating
    window.hidesOnDeactivate = false
    window.canHide = false
    window.isReleasedWhenClosed = false
    window.isMovableByWindowBackground = true
    window.acceptsMouseMovedEvents = true
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.animationBehavior = .none
    self.window = window
    window.contentView = NSHostingView(
      rootView: PreviewContainer { [weak self] presentation in
        self?.resize(for: presentation)
      })
    if let visible = NSScreen.main?.visibleFrame {
      window.setFrameOrigin(NSPoint(x: visible.minX + 18, y: visible.minY + 18))
    }
    window.orderFrontRegardless()
    self.window = window

    if let capturePath = ProcessInfo.processInfo.environment["DAYFLOW_CAPTURE_PATH"] {
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak window] in
        guard let contentView = window?.contentView,
          let image = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds)
        else { return }
        contentView.cacheDisplay(in: contentView.bounds, to: image)
        guard let data = image.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: capturePath), options: .atomic)
      }
    }
  }

  private func resize(for presentation: FocusOrbPresentation?) {
    guard let window else { return }
    let size = panelSize(for: presentation)
    var frame = NSRect(origin: window.frame.origin, size: size)
    if let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
      frame.origin.x = min(max(frame.origin.x, visible.minX + 8), visible.maxX - size.width - 8)
      frame.origin.y = min(max(frame.origin.y, visible.minY + 8), visible.maxY - size.height - 8)
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0
      window.setFrame(frame, display: true, animate: false)
    }
  }

  private func panelSize(for presentation: FocusOrbPresentation?) -> NSSize {
    switch presentation {
    case nil: return NSSize(width: 280, height: 96)
    case .compact(.archive): return NSSize(width: 410, height: 106)
    case .compact(.record): return NSSize(width: 410, height: 326)
    case .compact(.plan): return NSSize(width: 410, height: 204)
    case .compact(.idea): return NSSize(width: 410, height: 170)
    case .main(.record): return NSSize(width: 760, height: 438)
    case .main: return NSSize(width: 760, height: 438)
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  func applicationWillTerminate(_ notification: Notification) {
    HourlyTaskJournalModel.shared.flushDraft()
  }
}

private final class PreviewFloatingPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

private extension FocusOrbFunction {
  var previewColor: Color {
    switch self {
    case .archive: return Color(red: 1, green: 0.28, blue: 0.62)
    case .record: return Color(red: 0.12, green: 0.58, blue: 1)
    case .plan: return Color(red: 0.31, green: 0.92, blue: 0.49)
    case .idea: return Color(red: 1, green: 0.84, blue: 0.20)
    }
  }
}

private struct PreviewContainer: View {
  let onPresentationChange: (FocusOrbPresentation?) -> Void
  @State private var presentation: FocusOrbPresentation? = Self.initialPresentation
  @State private var lastOpenedPresentation: FocusOrbPresentation?
  @State private var hoveredFunction: FocusOrbFunction?
  @State private var interaction = FocusOrbInteraction()
  @State private var collapseTask: Task<Void, Never>?
  @State private var hoverTask: Task<Void, Never>?
  @State private var isPressingOrb = false
  @State private var pressedSelection: FocusOrbPresentation?
  @State private var recent: [FocusOrbFunction: [(String, String)]] = [
    .archive: [
      (
        "Robot learning evaluation",
        "A compact comparison of evaluation protocols, task definitions, success metrics, and the implementation details needed before the next benchmark run."
      ),
      (
        "VLA datasets",
        "An overview of dataset splits, observation fields, action sampling settings, and the caveats that matter when reproducing the reported results."
      ),
    ],
    .record: [
      ("Dayflow research journal", "Refined the focus orb and unified the hourly review flow."),
      ("LingBot-VA", "Checked the latest evaluation notes and open questions."),
      ("InternData", "Compared dataset fields and marked follow-up checks."),
      ("Dayflow research journal", "Aligned the timeline panel with the native glass treatment."),
      ("LingBot-VA", "Reviewed the current checkpoint and deployment notes."),
      ("Research", "Collected references for the next evaluation pass."),
      ("Dayflow research journal", "Simplified the archive entry and generated tag choices."),
      ("Planning", "Queued the long-running items that need another status check."),
    ],
    .plan: [
      ("Long-running evaluation", "Check the 50k checkpoint and compare success rates tomorrow."),
      ("Research digest", "Review the nightly archive summary at 21:00."),
    ],
    .idea: [
      ("Timeline", "Group confirmed activity by project before showing details."),
      ("Archive", "Let generated tags become reusable filters."),
    ],
  ]

  private static var initialPresentation: FocusOrbPresentation? {
    switch ProcessInfo.processInfo.environment["DAYFLOW_PREVIEW_STATE"] {
    case "compact": return .compact(.record)
    case "history": return .main(.record)
    case "archive": return .compact(.archive)
    case "archive-main": return .main(.archive)
    case "plan": return .compact(.plan)
    case "idea": return .compact(.idea)
    default: return nil
    }
  }

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      Color.clear
        .contentShape(Rectangle())
        .onTapGesture { presentation = nil }
      sidebar.zIndex(30)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    .transaction { transaction in
      transaction.animation = nil
      transaction.disablesAnimations = true
    }
    .onDisappear { collapseTask?.cancel(); hoverTask?.cancel() }
    .onAppear {
      if let entries = try? PreviewItemStore.load() {
        for (key, items) in entries {
          if let function = FocusOrbFunction(rawValue: key) {
            recent[function] = items.map { ($0.field, $0.note) }
          }
        }
      }
      if let presentation { lastOpenedPresentation = presentation }
      onPresentationChange(presentation)
    }
    .onChange(of: presentation) { _, value in
      if let value { lastOpenedPresentation = value }
      onPresentationChange(value)
    }
  }

  private var sidebar: some View {
    ZStack(alignment: .bottomLeading) {
      Color.clear

      if let presentation {
        Group {
          switch presentation {
          case .compact(let function):
            PreviewCompactPanel(function: function, onSave: save)
          case .main(let function):
            PreviewMainPanel(
              selected: function,
              recent: recent,
              onSelect: {
                self.presentation = .main($0)
                if $0 == .record { HourlyTaskJournalModel.shared.openCurrentHour() }
              },
              onSave: save)
          }
        }
        .padding(.leading, 10)
        .background(.regularMaterial, in: PreviewBubbleShape(pointerOffsetFromBottom: pointerOffset))
        .overlay(
          PreviewBubbleShape(pointerOffsetFromBottom: pointerOffset)
            .stroke(Color.white.opacity(0.16), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.3), radius: 22, y: 10)
        .fixedSize()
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
                let function = function(at: location)
                guard hoveredFunction != function else { return }
                hoveredFunction = function
                let target = interaction.hover(function, current: presentation, previous: lastOpenedPresentation)
                if presentation != target {
                  presentation = target
                  if presentation?.function == .record { HourlyTaskJournalModel.shared.openCurrentHour() }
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
                    target = interaction.doubleClick(function(at: event.location),
                      current: presentation, previous: lastOpenedPresentation)
                  case .second(let event):
                    target = pressedSelection ?? interaction.click(function(at: event.location),
                      current: presentation, previous: lastOpenedPresentation)
                  }
                  guard presentation != target else { return }
                  presentation = target
                  if target.function == .record { HourlyTaskJournalModel.shared.openCurrentHour() }
                })
            .simultaneousGesture(
              DragGesture(minimumDistance: 0)
                .onChanged { event in
                  guard !isPressingOrb else { return }
                  isPressingOrb = true
                  hoverTask?.cancel()
                  pressedSelection = interaction.showsColorRegions || presentation == nil
                    ? interaction.click(function(at: event.startLocation),
                        current: presentation, previous: lastOpenedPresentation)
                    : presentation
                  if interaction.showsColorRegions, presentation?.function != .record {
                    presentation = pressedSelection
                  }
                  interaction.beginPress()
                }
                .onEnded { _ in isPressingOrb = false })
            .accessibilityLabel(selectedOrbFunction?.title ?? "Focus orb")
            .help("停留预选，点击锁定后移入面板；返回光球重新选择，双击切换大小")

          Button(action: advanceRecord) {
            Image(systemName: "arrow.up")
              .font(.system(size: 10, weight: .bold))
              .foregroundStyle(.primary.opacity(0.82))
              .frame(width: 28, height: 20)
              .background(.regularMaterial, in: Capsule())
              .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.7))
              .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
          }
          .buttonStyle(.plain)
          .onHover { pointer(.record, inside: $0) }
        }

        if presentation == nil {
          TimelineView(.periodic(from: .now, by: 1)) { context in
            OrbClockStrip(countdown: countdown(at: context.date), date: context.date)
          }
          .fixedSize(horizontal: true, vertical: false)
          .layoutPriority(1)
        }
      }
      .padding(.leading, 17)
      .padding(.bottom, 20)
      .zIndex(50)
    }
    .frame(width: 80, alignment: .leading)
  }

  private func function(at location: CGPoint) -> FocusOrbFunction {
    FocusOrbPalette.function(at: CGPoint(x: location.x / 46, y: location.y / 46))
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

  private func scheduleHover() {
    hoverTask?.cancel()
    hoverTask = Task { @MainActor in
      do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
      guard let target = interaction.settledHover(current: presentation), target != presentation else { return }
      presentation = target
      if target.function == .record { HourlyTaskJournalModel.shared.openCurrentHour() }
    }
  }

  private var selectedOrbFunction: FocusOrbFunction? {
    if interaction.showsColorRegions { return nil }
    guard presentation?.function != .record else { return nil }
    return presentation?.function ?? hoveredFunction
  }

  private var isRecordMain: Bool {
    if let presentation, case .main(.record) = presentation { return true }
    return false
  }

  private var pointerOffset: CGFloat? {
    FocusOrbPanelLayout.pointerOffset(for: presentation)
  }

  private func advanceRecord() {
    HourlyTaskJournalModel.shared.openCurrentHour()
    switch presentation {
    case .compact(.record): presentation = .main(.record)
    case .main(.record): presentation = .compact(.record)
    default: presentation = .compact(.record)
    }
  }

  private func countdown(at date: Date) -> String {
    let hourStart = Calendar.current.dateInterval(of: .hour, for: date)?.start ?? date
    let nextHour = Calendar.current.date(byAdding: .hour, value: 1, to: hourStart) ?? date
    let remaining = max(0, Int(nextHour.timeIntervalSince(date)))
    return String(format: "%02d:%02d", remaining / 60, remaining % 60)
  }

  private func save(_ function: FocusOrbFunction, _ field: String, _ note: String) {
    guard !field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    do {
      let item = PreviewSavedItem(field: field.isEmpty ? "Untitled" : field, note: note)
      try PreviewItemStore.save(item, kind: function)
      recent[function, default: []].insert((item.field, item.note), at: 0)
      NotificationCenter.default.post(name: .previewItemSaved, object: function.rawValue)
    } catch { NSSound.beep() }
  }
}


private struct PreviewCompactPanel: View {
  let function: FocusOrbFunction
  let onSave: (FocusOrbFunction, String, String) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if function != .archive {
        PreviewPanelHeader(function: function)
      }
      if function == .record {
        HourlyTaskProgressView()
      } else {
        PreviewForm(function: function, onSave: onSave)
      }
    }
    .frame(width: 292, alignment: .leading)
    .padding(.horizontal, 14)
    .padding(.vertical, FocusOrbPanelLayout.compactVerticalPadding)
  }
}

private struct PreviewRecordDeck: View {
  let onSave: (FocusOrbFunction, String, String) -> Void

  var body: some View {
    VStack(spacing: -9) {
      PreviewForm(function: .record, onSave: onSave)
        .padding(9)
        .frame(width: 290)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(Color.white.opacity(0.14), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.16), radius: 10, y: 5)
        .zIndex(3)

      ForEach(Array(Self.previous.enumerated()), id: \.offset) { index, item in
        PreviewRecentRow(field: item.0, note: item.1, color: FocusOrbFunction.record.previewColor)
          .padding(.horizontal, 12)
          .frame(width: 280, height: 58, alignment: .top)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          .scaleEffect(1 - CGFloat(index + 1) * 0.025, anchor: .top)
          .opacity(0.82 - Double(index) * 0.14)
          .zIndex(Double(2 - index))
      }
    }
  }

  private static let previous = [
    ("LingBot-VA", "Reviewed evaluation notes and the latest run status."),
    ("InternData", "Compared dataset fields and marked follow-up checks."),
  ]
}

private struct PreviewMainPanel: View {
  let selected: FocusOrbFunction
  let recent: [FocusOrbFunction: [(String, String)]]
  let onSelect: (FocusOrbFunction) -> Void
  let onSave: (FocusOrbFunction, String, String) -> Void

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        ForEach(FocusOrbFunction.allCases) { function in
          Button { onSelect(function) } label: {
            HStack(spacing: 6) {
              Circle().fill(function.previewColor).frame(width: 8, height: 8)
              Text(function.title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(selected == function ? .primary : .secondary)
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(selected == function ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.clear), in: Capsule())
          }
          .buttonStyle(.plain)
        }
        Spacer()
      }
      .padding(12)
      Divider().opacity(0.45)

      if selected == .record {
        HStack(alignment: .top, spacing: 12) {
          VStack(alignment: .leading, spacing: 8) {
            PreviewPanelHeader(function: .record)
            HourlyTaskProgressView()
          }
          .frame(width: 260, alignment: .topLeading)
          Divider().opacity(0.45)
          HourlyTaskBoardView()
            .frame(width: 350, height: 318, alignment: .topLeading)
        }
        .padding(12)
      } else {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 8) {
          if selected != .archive {
            PreviewPanelHeader(function: selected)
          }
          PreviewForm(function: selected, onSave: onSave)
        }
        .frame(width: 260, alignment: .topLeading)
        Divider().opacity(0.45)
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array((recent[selected] ?? []).enumerated()), id: \.offset) { _, item in
              if selected == .archive {
                PreviewArchiveRow(title: item.0, detail: item.1)
              } else {
                PreviewRecentRow(field: item.0, note: item.1, color: selected.previewColor)
              }
            }
          }
        }
        .frame(width: 260, height: 220, alignment: .topLeading)
      }
      .padding(12)
      }
    }
    .frame(
      width: 670,
      height: 400)
  }
}

private struct PreviewTodayTimeBars: View {
  private let items: [(String, String, Double, [(Double, Double)])] = [
    ("Dayflow", "Record panel", 2.5, [(0.36, 0.42), (0.55, 0.60)]),
    ("LingBot-VA", "Evaluation debug", 1.75, [(0.43, 0.50)]),
    ("InternData", "Dataset review", 1.0, [(0.63, 0.67)]),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Today").font(.system(size: 14, weight: .semibold))
        Spacer()
        Text("5h 15m")
          .font(.system(size: 11.5, weight: .semibold, design: .rounded))
          .foregroundStyle(FocusOrbFunction.record.previewColor)
      }
      HStack(spacing: 8) {
        Color.clear.frame(width: 92, height: 1)
        HStack {
          Text("00"); Spacer(); Text("06"); Spacer(); Text("12"); Spacer(); Text("18"); Spacer(); Text("24")
        }
        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
        .foregroundStyle(.tertiary)
        Color.clear.frame(width: 38, height: 1)
      }
      HStack(spacing: 8) {
        Color.clear.frame(width: 92, height: 12)
        GeometryReader { geometry in
          marker(.archive, at: 0.48, in: geometry)
          marker(.plan, at: 0.58, in: geometry)
          marker(.idea, at: 0.64, in: geometry)
        }
        .frame(height: 12)
        Color.clear.frame(width: 38, height: 1)
      }
      ForEach(Array(items.enumerated()), id: \.offset) { index, item in
        HStack(spacing: 8) {
          VStack(alignment: .leading, spacing: 2) {
            Text(item.0).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
            Text(item.1).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1)
          }
          .frame(width: 92, alignment: .leading)
          GeometryReader { geometry in
            ZStack(alignment: .leading) {
              Capsule().fill(Color.primary.opacity(0.07))
              ForEach(Array(item.3.enumerated()), id: \.offset) { _, segment in
                Capsule()
                  .fill(FocusOrbFunction.record.previewColor.opacity(max(0.5, 0.92 - Double(index) * 0.08)))
                  .frame(width: geometry.size.width * (segment.1 - segment.0))
                  .offset(x: geometry.size.width * segment.0)
              }
            }
          }
          .frame(height: 12)
          Text(durationLabel(item.2))
            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .frame(width: 38, alignment: .trailing)
        }
        .frame(height: 34)
      }
    }
  }

  private func marker(
    _ function: FocusOrbFunction,
    at fraction: CGFloat,
    in geometry: GeometryProxy
  ) -> some View {
    Circle()
      .fill(function.previewColor)
      .frame(width: 7, height: 7)
      .shadow(color: function.previewColor.opacity(0.45), radius: 4)
      .offset(x: geometry.size.width * fraction - 3.5, y: 2)
  }

  private func durationLabel(_ hours: Double) -> String {
    let minutes = Int((hours * 60).rounded())
    if minutes % 60 == 0 { return "\(minutes / 60)h" }
    return "\(minutes / 60)h \(minutes % 60)m"
  }
}

private struct PreviewPanelHeader: View {
  let function: FocusOrbFunction
  var body: some View {
    HStack(spacing: 8) {
      Circle().fill(function.previewColor).frame(width: 9, height: 9)
      Text(function.title).font(.system(size: 13, weight: .semibold))
      Spacer()
    }
  }
}

private struct PreviewForm: View {
  let function: FocusOrbFunction
  let onSave: (FocusOrbFunction, String, String) -> Void
  @State private var url = ""
  @State private var field = "Dayflow"
  @State private var summary = "Refine the floating record panel"
  @State private var note = "Connected activity across Codex workspaces."
  @State private var activityType: ResearchActivityType = .coding
  @State private var isCompleted = false
  @State private var remindAt = Date().addingTimeInterval(24 * 60 * 60)
  @State private var hasDeadline = false

  var body: some View {
    Group {
      if function == .archive {
        HStack(alignment: .center, spacing: 7) {
          FocusOrbPasteableField(prompt: "Paste a link", text: $url)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
          PreviewArrowButton(function: function, action: archive)
        }
        .frame(height: FocusOrbPanelLayout.archiveInputHeight, alignment: .center)
      } else {
        VStack(alignment: .leading, spacing: 7) {
          if function == .record {
            HStack {
              Text("2:00 PM–3:00 PM")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
              Spacer()
              Button { isCompleted.toggle() } label: {
                Image(systemName: isCompleted ? "checkmark.circle.fill" : "arrow.right.circle.fill")
                  .font(.system(size: 14, weight: .semibold))
                  .foregroundStyle(function.previewColor)
              }
              .buttonStyle(.plain)
            }
            PreviewGlassField("10-word summary", text: $summary)
          }
          HStack(spacing: 7) {
            PreviewGlassField(fieldPrompt, text: $field)
            if function == .record {
              Picker("Type", selection: $activityType) {
                ForEach(ResearchActivityType.allCases) { type in Text(type.title).tag(type) }
              }
              .labelsHidden()
              .controlSize(.small)
              .frame(width: 112, height: 32)
            }
          }
          if function == .record {
            HStack(spacing: 5) {
              previewTag("#dayflow-research")
              previewTag("#coding")
            }
            Button {} label: {
              HStack(spacing: 4) {
                Image(systemName: "arrow.turn.down.right")
                Text("Continue Codex activity").lineLimit(1)
              }
              .font(.system(size: 9.5, weight: .medium))
              .foregroundStyle(function.previewColor)
              .padding(.horizontal, 7)
              .frame(height: 22)
              .background(function.previewColor.opacity(0.1), in: Capsule())
            }
            .buttonStyle(.plain)
          }
          HStack(spacing: 7) {
            PreviewGlassEditor("Note", text: $note, height: function == .record ? 44 : 50)
            PreviewArrowButton(
              function: function,
              action: { onSave(function, field, note) })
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
    .id(function)
  }

  private func archive() {
    let value = url.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let link = URL(string: value), ["https", "http"].contains(link.scheme?.lowercased() ?? ""),
      link.host != nil else { NSSound.beep(); return }
    onSave(.archive, value, "链接已保存，内容待整理。")
  }

  private var fieldPrompt: String {
    switch function {
    case .archive: return "Link"
    case .record: return "Project"
    case .plan: return "灵感记 / project or thread"
    case .idea: return "Field"
    }
  }

  private func previewTag(_ text: String) -> some View {
    Text(text)
      .font(.system(size: 9.5, weight: .semibold))
      .foregroundStyle(FocusOrbFunction.record.previewColor)
      .padding(.horizontal, 7)
      .frame(height: 20)
      .background(FocusOrbFunction.record.previewColor.opacity(0.12), in: Capsule())
  }

}

private struct PreviewGlassField: View {
  let prompt: String
  @Binding var text: String
  init(_ prompt: String, text: Binding<String>) { self.prompt = prompt; _text = text }
  var body: some View {
    TextField(prompt, text: $text)
      .font(.system(size: 12.5))
      .textFieldStyle(.plain)
      .padding(.horizontal, 10)
      .frame(height: 32)
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
  }
}

private struct PreviewGlassEditor: View {
  let prompt: String
  @Binding var text: String
  let height: CGFloat
  init(_ prompt: String, text: Binding<String>, height: CGFloat) {
    self.prompt = prompt
    _text = text
    self.height = height
  }
  var body: some View {
    ZStack(alignment: .topLeading) {
      TextEditor(text: $text)
        .font(.system(size: 12.5))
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

private struct PreviewArrowButton: View {
  let function: FocusOrbFunction
  let action: () -> Void
  @State private var successTrigger = 0

  var body: some View {
    Button(action: action) {
      Image(systemName: "arrow.up")
        .font(.system(size: 11, weight: .bold))
        .foregroundStyle(.white)
        .frame(width: 32, height: 32)
        .background(function.previewColor, in: Circle())
        .overlay(Circle().stroke(Color.white.opacity(0.26), lineWidth: 0.7))
    }
    .buttonStyle(.plain)
    .saveCelebration(trigger: successTrigger, color: function.previewColor)
    .onReceive(NotificationCenter.default.publisher(for: .previewItemSaved)) { notification in
      if notification.object as? String == function.rawValue { successTrigger += 1 }
    }
  }
}

private struct PreviewRecentRow: View {
  let field: String
  let note: String
  let color: Color
  var body: some View {
    HStack(alignment: .top, spacing: 9) {
      Circle().fill(color.opacity(0.9)).frame(width: 7, height: 7).padding(.top, 5)
      VStack(alignment: .leading, spacing: 3) {
        Text(field).font(.system(size: 12, weight: .semibold)).lineLimit(2)
        Text(note).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
      }
      Spacer()
    }
    .padding(.vertical, 10)
    .overlay(alignment: .bottom) { Divider().opacity(0.35) }
  }
}

private struct PreviewArchiveRow: View {
  let title: String
  let detail: String

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title)
        .font(.system(size: 12, weight: .semibold))
        .lineLimit(2)
      Text("arxiv.org   #paper  #robotics")
        .font(.system(size: 9.5, weight: .medium))
        .foregroundStyle(FocusOrbFunction.archive.previewColor.opacity(0.9))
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

private struct PreviewBubbleShape: Shape {
  let pointerOffsetFromBottom: CGFloat?

  func path(in rect: CGRect) -> Path {
    let inset: CGFloat = 10
    let radius: CGFloat = 8
    let pointerHalfHeight: CGFloat = 8
    let body = CGRect(x: inset, y: 0, width: rect.width - inset, height: rect.height)
    let pointerY = min(
      body.maxY - radius - pointerHalfHeight,
      max(body.minY + radius + pointerHalfHeight,
        pointerOffsetFromBottom.map { body.maxY - $0 } ?? body.midY))
    var path = Path()
    path.move(to: CGPoint(x: body.minX + radius, y: body.minY))
    path.addLine(to: CGPoint(x: body.maxX - radius, y: body.minY))
    path.addQuadCurve(to: CGPoint(x: body.maxX, y: body.minY + radius), control: CGPoint(x: body.maxX, y: body.minY))
    path.addLine(to: CGPoint(x: body.maxX, y: body.maxY - radius))
    path.addQuadCurve(to: CGPoint(x: body.maxX - radius, y: body.maxY), control: CGPoint(x: body.maxX, y: body.maxY))
    path.addLine(to: CGPoint(x: body.minX + radius, y: body.maxY))
    path.addQuadCurve(to: CGPoint(x: body.minX, y: body.maxY - radius), control: CGPoint(x: body.minX, y: body.maxY))
    path.addLine(to: CGPoint(x: body.minX, y: pointerY + pointerHalfHeight))
    path.addLine(to: CGPoint(x: rect.minX, y: pointerY))
    path.addLine(to: CGPoint(x: body.minX, y: pointerY - pointerHalfHeight))
    path.addLine(to: CGPoint(x: body.minX, y: body.minY + radius))
    path.addQuadCurve(to: CGPoint(x: body.minX + radius, y: body.minY), control: CGPoint(x: body.minX, y: body.minY))
    path.closeSubpath()
    return path
  }
}
