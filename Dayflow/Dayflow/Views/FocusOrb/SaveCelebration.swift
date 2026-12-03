import SwiftUI

extension View {
  func saveCelebration(trigger: Int, color: Color) -> some View {
    modifier(SaveCelebration(trigger: trigger, color: color))
  }
}

private struct SaveCelebration: ViewModifier {
  let trigger: Int
  let color: Color
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var startedAt: Date?

  func body(content: Content) -> some View {
    content.overlay {
      if let startedAt {
        if reduceMotion {
          Image(systemName: "checkmark")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(color, in: Circle())
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
          TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let progress = min(1, max(0, context.date.timeIntervalSince(startedAt) / 0.8))
            Canvas { canvas, size in
              let palette: [Color] = [color, .pink, .yellow, .mint, .cyan]
              for index in 0..<14 {
                let angle = Double(index) * .pi * 2 / 14
                let distance = 8 + (1 - pow(1 - progress, 3)) * Double(13 + index % 6)
                let x = size.width / 2 + cos(angle) * distance
                let y = size.height / 2 + sin(angle) * distance - 5 * sin(progress * .pi)
                var particle = canvas
                particle.opacity = max(0, 1 - pow(progress, 2))
                particle.translateBy(x: x, y: y)
                particle.rotate(by: .radians(angle + progress * Double(index % 2 == 0 ? 5 : -5)))
                particle.fill(Path(roundedRect: CGRect(x: -1.3, y: -2.5, width: 2.6, height: 5),
                  cornerRadius: 0.7), with: .color(palette[index % palette.count]))
              }
            }
            .frame(width: 60, height: 60)
          }
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        }
      }
    }
    .onChange(of: trigger) { _, _ in startedAt = Date() }
    .task(id: startedAt) {
      // No effect on view creation: only a newly observed successful save.
      guard startedAt != nil else { return }
      do { try await Task.sleep(for: .milliseconds(850)) }
      catch { return }
      startedAt = nil
    }
  }
}
