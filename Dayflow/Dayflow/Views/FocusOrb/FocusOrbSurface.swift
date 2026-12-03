import SwiftUI

struct FocusOrbSurface: View {
  let selected: FocusOrbFunction?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let blendedImage: CGImage = {
    let size = 128
    var bytes = [UInt8]()
    bytes.reserveCapacity(size * size * 4)
    for y in 0..<size {
      for x in 0..<size {
        let rgb = FocusOrbPalette.rgb(at: CGPoint(x: Double(x) / Double(size - 1), y: Double(y) / Double(size - 1)))
        bytes += [UInt8((rgb.0 * 255).rounded()), UInt8((rgb.1 * 255).rounded()), UInt8((rgb.2 * 255).rounded()), 255]
      }
    }
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
      bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
      decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
  }()

  private var selectedColor: Color? {
    guard let selected, let zone = FocusOrbPalette.zones.first(where: { $0.function == selected }) else { return nil }
    return Color(red: zone.rgb.0, green: zone.rgb.1, blue: zone.rgb.2)
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
    TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
      let phase = reduceMotion ? 0 : sin(timeline.date.timeIntervalSinceReferenceDate * 0.7)
      ZStack {
        if let color = selectedColor {
          shape.fill(color)
        } else {
          Image(decorative: Self.blendedImage, scale: 1)
            .resizable().interpolation(.high)
        }
      }
      .clipShape(shape)
      // Only the gloss breathes. Moving color centers would move click targets.
      .overlay(shape.fill(LinearGradient(
        colors: [.white.opacity(0.26 + 0.04 * phase), .clear, .black.opacity(0.08)],
        startPoint: .topLeading, endPoint: .bottomTrailing)))
      .overlay(shape.stroke(.white.opacity(0.38), lineWidth: 0.8))
      .shadow(color: .black.opacity(0.28), radius: 8, y: 4)
      .shadow(color: selectedColor?.opacity(0.18) ?? .clear, radius: 6, y: 2)
    }
  }
}
