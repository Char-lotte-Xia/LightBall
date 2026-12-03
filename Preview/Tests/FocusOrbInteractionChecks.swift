import Foundation

@main
struct FocusOrbInteractionChecks {
  static func main() {
    var state = FocusOrbInteraction()
    let now = Date(timeIntervalSince1970: 100)
    state.pointer(.orb, inside: true, now: now)
    var page = state.hover(.archive, current: nil, previous: .compact(.idea))
    precondition(page == .compact(.idea), "Re-entry restores the last page, not the entry sector")
    page = state.hover(.plan, current: page, previous: nil, now: now)
    precondition(page == .compact(.idea), "Passing a sector must not immediately switch")
    precondition(state.settledHover(current: page, at: now.addingTimeInterval(0.19)) == page)
    page = state.settledHover(current: page, at: now.addingTimeInterval(0.21))!
    precondition(page == .compact(.plan))
    _ = state.hover(.idea, current: page, previous: nil, now: now)
    page = state.settledHover(current: page, at: now.addingTimeInterval(0.21))!
    precondition(page == .compact(.idea))
    state.pointer(.orb, inside: false, now: now)
    state.pointer(.panel, inside: true, now: now.addingTimeInterval(0.1))
    precondition(!state.shouldClose(at: now.addingTimeInterval(2)), "Editing the panel must hold it open")
    state.pointer(.panel, inside: false, now: now.addingTimeInterval(3))
    precondition(!state.shouldClose(at: now.addingTimeInterval(3.9)))
    precondition(state.shouldClose(at: now.addingTimeInterval(4)))
    state.pointer(.orb, inside: true, now: now.addingTimeInterval(4.1))
    precondition(!state.shouldClose(at: now.addingTimeInterval(5)))
    precondition(state.hover(.archive, current: nil, previous: .main(.idea)) == .main(.idea))
    _ = state.hover(.plan, current: .main(.idea), previous: nil, now: now)
    precondition(state.settledHover(current: .main(.idea), at: now.addingTimeInterval(0.21)) == .main(.plan))
    state.pointer(.orb, inside: false, now: now.addingTimeInterval(6))
    state.pointer(.record, inside: true, now: now.addingTimeInterval(6.5))
    precondition(!state.shouldClose(at: now.addingTimeInterval(8)))
    for function in FocusOrbFunction.allCases {
      let expanded = state.doubleClick(.archive, current: .compact(function), previous: nil)
      precondition(expanded == .main(function), "Double-click expands the current function")
      let compact = state.doubleClick(.idea, current: expanded, previous: nil)
      precondition(compact == .compact(function), "Double-click collapses without changing function")
      precondition(state.click(.plan, current: compact, previous: nil) == .compact(.plan),
        "Single-click selects its sector while preserving size")
    }
    precondition(state.doubleClick(.archive, current: nil, previous: .main(.plan)) == .compact(.plan))
    precondition(state.doubleClick(.idea, current: nil, previous: nil) == .main(.idea))
    var crossing = FocusOrbInteraction()
    crossing.pointer(.orb, inside: true, now: now)
    _ = crossing.hover(.archive, current: .compact(.archive), previous: nil, now: now)
    crossing.beginPress()
    _ = crossing.hover(.idea, current: .compact(.archive), previous: nil, now: now)
    precondition(crossing.settledHover(current: .compact(.archive), at: now.addingTimeInterval(1)) == .compact(.archive), "Click lock protects red while crossing yellow, including before tap arbitration")
    crossing.pointer(.orb, inside: false, now: now)
    crossing.pointer(.panel, inside: true, now: now)
    precondition(crossing.settledHover(current: .compact(.archive), at: now.addingTimeInterval(1)) == .compact(.archive))
    crossing.pointer(.panel, inside: false, now: now)
    crossing.pointer(.orb, inside: true, now: now)
    _ = crossing.hover(.idea, current: .compact(.archive), previous: nil, now: now)
    precondition(crossing.settledHover(current: .compact(.archive), at: now.addingTimeInterval(0.21)) == .compact(.idea), "Return from panel unlocks")
    crossing.pointer(.orb, inside: false, now: now)
    precondition(crossing.settledHover(current: .compact(.archive), at: now.addingTimeInterval(1)) == .compact(.archive), "A pending hover cannot fire after entering the gap")
    for previous in [FocusOrbPresentation.compact(.archive), .compact(.plan), .main(.archive)] {
      let selected = state.click(.idea, current: previous, previous: previous)
      precondition(selected.function == .idea, "A yellow click must override the previous red or green panel")
    }
    precondition(state.click(.idea, current: nil, previous: .compact(.archive)) == .compact(.idea))
    for (point, expected) in [(CGPoint(x: 0.6, y: 0.15), FocusOrbFunction.idea),
      (CGPoint(x: 0.15, y: 0.75), .plan), (CGPoint(x: 0.85, y: 0.8), .archive)] {
      precondition(FocusOrbPalette.function(at: point) == expected)
      let rgb = FocusOrbPalette.rgb(at: point)
      switch expected {
      case .idea: precondition(rgb.0 > rgb.2 && rgb.1 > rgb.2)
      case .plan: precondition(rgb.1 > rgb.0 && rgb.1 > rgb.2)
      case .archive: precondition(rgb.0 > rgb.1 && rgb.2 > rgb.1)
      case .record: preconditionFailure("Record uses its separate arrow")
      }
    }
    print("PASS: shared visible color/hit map, explicit color click, 200ms dwell, crossing lock, panel return, close/restore and double-click")
  }
}
