import Foundation

struct ArchivePasteModifiers: OptionSet, Sendable {
  let rawValue: UInt

  static let command = Self(rawValue: 1 << 0)
  static let control = Self(rawValue: 1 << 1)
}

enum ArchiveInputPolicy {
  static func initialText(fromClipboard: String) -> String { "" }

  static func acceptedPaste(modifiers: ArchivePasteModifiers, key: String) -> Bool {
    let normalizedKey = key.lowercased()
    return normalizedKey == "v" &&
      (modifiers.contains(.command) || modifiers.contains(.control))
  }
}

enum FocusOrbFunction: String, CaseIterable, Identifiable, Sendable {
  case archive
  case record
  case plan
  case idea

  var id: String { rawValue }

  var title: String {
    switch self {
    case .archive: return "Archive"
    case .record: return "Record"
    case .plan: return "Plan"
    case .idea: return "Idea"
    }
  }
}

enum FocusOrbPresentation: Equatable {
  case compact(FocusOrbFunction)
  case main(FocusOrbFunction)

  var function: FocusOrbFunction {
    switch self {
    case .compact(let function), .main(let function): return function
    }
  }
}

struct FocusOrbInteraction {
  enum Region: Hashable { case orb, panel, record }
  private var regions = Set<Region>()
  private var sector: FocusOrbFunction?
  private var sectorSince: Date?
  private var selectionLocked = false
  private var reachedPanel = false
  private(set) var closeAt: Date?
  var showsColorRegions: Bool { regions.contains(.orb) && !selectionLocked }

  mutating func pointer(_ region: Region, inside: Bool, now: Date = Date()) {
    let enteringOrb = region == .orb && inside && !regions.contains(.orb)
    if enteringOrb && (reachedPanel || shouldClose(at: now)) {
      selectionLocked = false
      reachedPanel = false
    }
    if region == .panel && inside { reachedPanel = true }
    if inside { regions.insert(region) } else { regions.remove(region) }
    if region == .orb && !inside { sector = nil; sectorSince = nil }
    closeAt = regions.isEmpty ? now.addingTimeInterval(1) : nil
  }

  mutating func hover(_ function: FocusOrbFunction, current: FocusOrbPresentation?,
    previous: FocusOrbPresentation?, now: Date = Date()) -> FocusOrbPresentation {
    if sector != function { sectorSince = now }
    sector = function
    // Restore first, and require deliberate movement before replacing a restored page.
    guard let current else {
      sectorSince = nil
      selectionLocked = false
      reachedPanel = false
      return previous ?? .compact(function)
    }
    return current
  }

  func settledHover(current: FocusOrbPresentation?, at now: Date = Date()) -> FocusOrbPresentation? {
    guard !selectionLocked, regions.contains(.orb), !regions.contains(.panel),
      let function = sector, let sectorSince, now.timeIntervalSince(sectorSince) >= 0.2,
      let current else { return current }
    if case .main = current { return .main(function) }
    return .compact(function)
  }

  mutating func beginPress() {
    selectionLocked = true
    sectorSince = nil
    reachedPanel = regions.contains(.panel)
  }

  func click(_ function: FocusOrbFunction, current: FocusOrbPresentation?,
    previous: FocusOrbPresentation?) -> FocusOrbPresentation {
    if case .main = current ?? previous { return .main(function) }
    return .compact(function)
  }

  func shouldClose(at now: Date = Date()) -> Bool {
    regions.isEmpty && closeAt.map { now >= $0 } == true
  }

  func doubleClick(_ function: FocusOrbFunction, current: FocusOrbPresentation?,
    previous: FocusOrbPresentation?) -> FocusOrbPresentation {
    switch current ?? previous ?? .compact(function) {
    case .compact(let selected): return .main(selected)
    case .main(let selected): return .compact(selected)
    }
  }
}

enum FocusOrbPalette {
  struct Zone {
    let function: FocusOrbFunction
    let center: CGPoint
    let rgb: (Double, Double, Double)
  }

  // Stable visible locations. Rendering and hit-testing use identical weights.
  static let zones = [
    Zone(function: .idea, center: CGPoint(x: 0.60, y: 0.18), rgb: (1, 0.88, 0.22)),
    Zone(function: .plan, center: CGPoint(x: 0.18, y: 0.76), rgb: (0.31, 0.94, 0.52)),
    Zone(function: .archive, center: CGPoint(x: 0.84, y: 0.78), rgb: (1, 0.31, 0.62)),
  ]

  static func weights(at point: CGPoint) -> [Double] {
    zones.map {
      let dx = Double(point.x - $0.center.x), dy = Double(point.y - $0.center.y)
      return exp(-(dx * dx + dy * dy) / 0.12)
    }
  }

  static func function(at point: CGPoint) -> FocusOrbFunction {
    let weights = weights(at: point)
    let index = weights.indices.max { weights[$0] < weights[$1] } ?? 0
    return zones[index].function
  }

  static func rgb(at point: CGPoint) -> (Double, Double, Double) {
    let weights = weights(at: point)
    let total = max(weights.reduce(0, +), Double.leastNonzeroMagnitude)
    var result = (0.0, 0.0, 0.0)
    for (zone, weight) in zip(zones, weights) {
      result.0 += zone.rgb.0 * weight / total
      result.1 += zone.rgb.1 * weight / total
      result.2 += zone.rgb.2 * weight / total
    }
    return result
  }
}

enum FocusOrbPanelLayout {
  static let compactVerticalPadding: CGFloat = 13
  static let archiveInputHeight: CGFloat = 32
  // Launcher bottom padding + record button + spacing + half the orb.
  static let orbCenterFromBottom: CGFloat = 20 + 20 + 2 + 46 / 2

  static func verticalOffset(for presentation: FocusOrbPresentation) -> CGFloat {
    if presentation == .compact(.archive) {
      return archiveInputHeight / 2 + compactVerticalPadding - orbCenterFromBottom
    }
    return -3
  }

  static func pointerOffset(for presentation: FocusOrbPresentation?) -> CGFloat? {
    // A compact archive bubble is centered on the orb, so its tip must use
    // the body's midpoint rather than the tall-panel bottom offset.
    presentation == .compact(.archive) ? nil : 61
  }
}

struct FocusOrbEntry: Identifiable, Equatable, Sendable {
  enum Status: String, Sendable {
    case queued
    case done
  }

  let id: Int64
  let kind: FocusOrbFunction
  let field: String
  let note: String
  let status: Status
  let remindAt: Date?
  let createdAt: Date
  let updatedAt: Date
}

struct FocusOrbTimelineMarker: Identifiable, Sendable {
  let id: String
  let kind: FocusOrbFunction
  let timestamp: Date
  let title: String
}

struct FocusOrbTimelineLink: Sendable {
  let id: Int64
  let title: String
  let createdAt: Date
}

enum FocusOrbTimelineMarkerBuilder {
  static func build(
    links: [FocusOrbTimelineLink],
    entries: [FocusOrbEntry],
    dayStart: Date,
    dayEnd: Date
  ) -> [FocusOrbTimelineMarker] {
    let archiveMarkers = links.compactMap { link -> FocusOrbTimelineMarker? in
      guard link.createdAt >= dayStart, link.createdAt < dayEnd else { return nil }
      return FocusOrbTimelineMarker(
        id: "archive-\(link.id)",
        kind: .archive,
        timestamp: link.createdAt,
        title: link.title)
    }
    let entryMarkers = entries.compactMap { entry -> FocusOrbTimelineMarker? in
      guard entry.createdAt >= dayStart, entry.createdAt < dayEnd else { return nil }
      return FocusOrbTimelineMarker(
        id: "\(entry.kind.rawValue)-\(entry.id)",
        kind: entry.kind,
        timestamp: entry.createdAt,
        title: entry.field.isEmpty ? entry.note : entry.field)
    }
    return (archiveMarkers + entryMarkers).sorted { $0.timestamp < $1.timestamp }
  }
}

enum ArchiveTagSuggester {
  static func suggestions(field: String, note: String, url: String) -> [String] {
    let combined = "\(field) \(note) \(url)".lowercased()
    let rules: [(String, [String])] = [
      ("robotics", ["robot", "vla", "wam", "embodied", "机器人"]),
      ("evaluation", ["eval", "benchmark", "metric", "评测", "基准"]),
      ("paper", ["arxiv", "paper", "论文", "文献"]),
      ("dataset", ["dataset", "data", "数据集"]),
      ("training", ["train", "checkpoint", "训练", "权重"]),
      ("product", ["design", "product", "交互", "产品"]),
      ("engineering", ["github", "code", "implementation", "代码", "实现"]),
      ("follow-up", ["follow", "track", "later", "跟进", "追踪"]),
    ]

    var values: [String] = []
    let cleanField = normalizedTag(field)
    if !cleanField.isEmpty { values.append(cleanField) }
    for (tag, keywords) in rules where keywords.contains(where: combined.contains) {
      values.append(tag)
    }
    if let host = URL(string: url)?.host?.replacingOccurrences(of: "www.", with: ""),
      !host.isEmpty
    {
      values.append(normalizedTag(host.components(separatedBy: ".").first ?? host))
    }

    var seen = Set<String>()
    return values.compactMap { value in
      let tag = normalizedTag(value)
      guard !tag.isEmpty, seen.insert(tag).inserted else { return nil }
      return "#\(tag)"
    }.prefix(6).map { $0 }
  }

  private static func normalizedTag(_ value: String) -> String {
    value
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
      .replacingOccurrences(of: "#", with: "")
      .replacingOccurrences(of: " ", with: "-")
      .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
  }
}
