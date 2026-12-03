import AppKit
import SwiftUI

struct ImportantLinkArchiveView: View {
  let links: [ImportantLinkItem]
  let digest: ImportantLinkDigest?
  let isSaving: Bool
  let isOrganizing: Bool
  let message: String?
  let initialURL: String
  let showsArchiveForm: Bool
  let onArchive: (String, String) -> Void
  let onOrganize: () -> Void
  let onOpen: (URL) -> Void

  @State private var urlText: String
  @State private var noteText = ""

  init(
    links: [ImportantLinkItem],
    digest: ImportantLinkDigest?,
    isSaving: Bool,
    isOrganizing: Bool,
    message: String?,
    initialURL: String,
    showsArchiveForm: Bool = true,
    onArchive: @escaping (String, String) -> Void,
    onOrganize: @escaping () -> Void,
    onOpen: @escaping (URL) -> Void
  ) {
    self.links = links
    self.digest = digest
    self.isSaving = isSaving
    self.isOrganizing = isOrganizing
    self.message = message
    self.initialURL = initialURL
    self.showsArchiveForm = showsArchiveForm
    self.onArchive = onArchive
    self.onOrganize = onOrganize
    self.onOpen = onOpen
    _urlText = State(initialValue: initialURL)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      Divider()
      if showsArchiveForm {
        archiveForm
        Divider()
      }
      library
    }
    .frame(width: 640, height: showsArchiveForm ? 620 : 420)
    .background(Color(nsColor: .windowBackgroundColor))
  }

  private var header: some View {
    HStack(spacing: 8) {
      Spacer()
      ImportantLinkCircleButton(
        systemName: "arrow.clockwise",
        isLoading: isOrganizing,
        isDisabled: isOrganizing,
        action: onOrganize)
        .help("Organize now")
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
  }

  private var archiveForm: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        TextField("https://example.com/article", text: $urlText)
          .textFieldStyle(.roundedBorder)

        Button {
          if let value = NSPasteboard.general.string(forType: .string) {
            urlText = value
          }
        } label: {
          Image(systemName: "doc.on.clipboard")
        }
        .buttonStyle(.bordered)
        .help("Paste link")

        Button {
          let rawURL = urlText
          guard ImportantLinkURLNormalizer.normalize(rawURL) != nil else {
            onArchive(rawURL, noteText)
            return
          }
          onArchive(rawURL, noteText)
          urlText = ""
          noteText = ""
        } label: {
          if isSaving {
            ProgressView().controlSize(.small)
          } else {
            Label("Archive", systemImage: "tray.and.arrow.down")
          }
        }
        .buttonStyle(.borderedProminent)
        .disabled(isSaving || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }

      ZStack(alignment: .topLeading) {
        TextEditor(text: $noteText)
          .font(.system(size: 12))
          .scrollContentBackground(.hidden)
          .padding(4)
        if noteText.isEmpty {
          Text("Why this matters")
            .font(.system(size: 12))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 9)
            .padding(.vertical, 9)
            .allowsHitTesting(false)
        }
      }
      .frame(height: 54)
      .background(Color(nsColor: .textBackgroundColor))
      .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .stroke(Color(nsColor: .separatorColor), lineWidth: 1))

      if let message, !message.isEmpty {
        Text(message)
          .font(.system(size: 11, weight: .medium))
          .foregroundStyle(.secondary)
          .lineLimit(2)
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 14)
  }

  private var library: some View {
    HStack(alignment: .top, spacing: 18) {
      recentLinks
      Divider()
      latestDigest
    }
    .padding(20)
  }

  private var recentLinks: some View {
    VStack(alignment: .leading, spacing: 0) {
      if links.isEmpty {
        Image(systemName: "link")
          .font(.system(size: 22))
          .foregroundStyle(.tertiary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(links) { link in
              linkRow(link)
              if link.id != links.last?.id { Divider() }
            }
          }
        }
      }
    }
    .frame(width: 268, height: showsArchiveForm ? 332 : 270, alignment: .topLeading)
  }

  private func linkRow(_ link: ImportantLinkItem) -> some View {
    Button {
      if let url = URL(string: link.normalizedURL) { onOpen(url) }
    } label: {
      HStack(alignment: .top, spacing: 8) {
        VStack(alignment: .leading, spacing: 3) {
          Text(link.displayTitle)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
          Text(link.host)
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .lineLimit(1)
          if !link.note.isEmpty {
            Text(link.note)
              .font(.system(size: 10))
              .foregroundStyle(.secondary)
              .lineLimit(2)
              .multilineTextAlignment(.leading)
          }
        }
      }
      .contentShape(Rectangle())
      .padding(.vertical, 9)
    }
    .buttonStyle(.plain)
  }

  private var latestDigest: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let digest {
        ScrollView {
          DigestMarkdownView(source: digest.summaryMarkdown)
        }
      } else {
        Image(systemName: "sparkles")
          .font(.system(size: 22))
          .foregroundStyle(.tertiary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .frame(width: 310, height: showsArchiveForm ? 332 : 270, alignment: .topLeading)
  }

}

struct ImportantLinkBubbleShape: Shape {
  var pointerOffsetFromBottom: CGFloat? = nil

  func path(in rect: CGRect) -> Path {
    let inset: CGFloat = 10
    let radius: CGFloat = 8
    let pointerHalfHeight: CGFloat = 8
    let body = CGRect(x: inset, y: 0, width: rect.width - inset, height: rect.height)
    let requestedPointerY = pointerOffsetFromBottom.map { body.maxY - $0 } ?? body.midY
    let pointerY = min(
      body.maxY - radius - pointerHalfHeight,
      max(body.minY + radius + pointerHalfHeight, requestedPointerY))

    var path = Path()
    path.move(to: CGPoint(x: body.minX + radius, y: body.minY))
    path.addLine(to: CGPoint(x: body.maxX - radius, y: body.minY))
    path.addQuadCurve(
      to: CGPoint(x: body.maxX, y: body.minY + radius),
      control: CGPoint(x: body.maxX, y: body.minY))
    path.addLine(to: CGPoint(x: body.maxX, y: body.maxY - radius))
    path.addQuadCurve(
      to: CGPoint(x: body.maxX - radius, y: body.maxY),
      control: CGPoint(x: body.maxX, y: body.maxY))
    path.addLine(to: CGPoint(x: body.minX + radius, y: body.maxY))
    path.addQuadCurve(
      to: CGPoint(x: body.minX, y: body.maxY - radius),
      control: CGPoint(x: body.minX, y: body.maxY))
    path.addLine(to: CGPoint(x: body.minX, y: pointerY + pointerHalfHeight))
    path.addLine(to: CGPoint(x: rect.minX, y: pointerY))
    path.addLine(to: CGPoint(x: body.minX, y: pointerY - pointerHalfHeight))
    path.addLine(to: CGPoint(x: body.minX, y: body.minY + radius))
    path.addQuadCurve(
      to: CGPoint(x: body.minX + radius, y: body.minY),
      control: CGPoint(x: body.minX, y: body.minY))
    path.closeSubpath()
    return path
  }
}

struct ImportantLinkBubbleSurface: View {
  var pointerOffsetFromBottom: CGFloat? = nil

  var body: some View {
    ZStack {
      ImportantLinkBubbleShape(pointerOffsetFromBottom: pointerOffsetFromBottom)
        .fill(.ultraThinMaterial)

      ImportantLinkBubbleShape(pointerOffsetFromBottom: pointerOffsetFromBottom)
        .fill(
          LinearGradient(
            colors: [
              Color.white.opacity(0.14),
              Color.white.opacity(0.035),
              Color.black.opacity(0.06),
            ],
            startPoint: .top,
            endPoint: .bottom))

      ImportantLinkBubbleShape(pointerOffsetFromBottom: pointerOffsetFromBottom)
        .stroke(Color.white.opacity(0.16), lineWidth: 0.8)
    }
  }
}

struct FlowingBlueOrb: View {
  let size: CGFloat

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
      let time = timeline.date.timeIntervalSinceReferenceDate
      let x = CGFloat(sin(time * 0.72)) * size * 0.16
      let y = CGFloat(cos(time * 0.58)) * size * 0.12

      ZStack {
        Circle()
          .fill(
            LinearGradient(
              colors: [
                Color(red: 0.10, green: 0.58, blue: 1.0),
                Color(red: 0.01, green: 0.34, blue: 0.92),
              ],
              startPoint: .topLeading,
              endPoint: .bottomTrailing))

        Circle()
          .fill(
            RadialGradient(
              colors: [Color.white.opacity(0.62), Color.clear],
              center: .center,
              startRadius: 0,
              endRadius: size * 0.42))
          .frame(width: size * 0.82, height: size * 0.82)
          .offset(x: x - size * 0.16, y: y - size * 0.18)
          .blur(radius: size * 0.05)

        Circle()
          .fill(
            RadialGradient(
              colors: [Color.cyan.opacity(0.42), Color.clear],
              center: .center,
              startRadius: 0,
              endRadius: size * 0.36))
          .frame(width: size * 0.72, height: size * 0.72)
          .offset(x: -x + size * 0.19, y: -y + size * 0.2)
          .blur(radius: size * 0.08)

        Circle()
          .fill(.ultraThinMaterial)
          .opacity(0.1)

        Ellipse()
          .fill(Color.white.opacity(0.3))
          .frame(width: size * 0.42, height: size * 0.13)
          .blur(radius: size * 0.035)
          .offset(x: -size * 0.11, y: -size * 0.27)
      }
      .clipShape(Circle())
      .overlay(Circle().stroke(Color.white.opacity(0.34), lineWidth: 0.8))
      .shadow(color: Color(nsColor: .systemBlue).opacity(0.34), radius: size * 0.2, y: 3)
      .frame(width: size, height: size)
    }
  }
}

struct ImportantLinkCircleButton: View {
  let systemName: String
  var isLoading = false
  var isDisabled = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      ZStack {
        Circle()
          .fill(
            LinearGradient(
              colors: [
                Color(red: 0.13, green: 0.59, blue: 1),
                Color(red: 0.01, green: 0.35, blue: 0.92),
              ],
              startPoint: .topLeading,
              endPoint: .bottomTrailing))
          .overlay(Circle().fill(.ultraThinMaterial).opacity(0.1))
          .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.8))
          .shadow(color: Color(nsColor: .systemBlue).opacity(0.28), radius: 7, y: 3)
        if isLoading {
          ProgressView()
            .controlSize(.small)
            .tint(.white)
        } else {
          Image(systemName: systemName)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.white)
        }
      }
      .frame(width: 32, height: 32)
    }
    .buttonStyle(.plain)
    .disabled(isDisabled)
    .opacity(isDisabled && !isLoading ? 0.45 : 1)
  }
}

struct ImportantLinkSendButton: View {
  var isLoading = false
  var isDisabled = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      ZStack {
        Circle()
          .fill(.ultraThinMaterial)
          .overlay(
            Circle()
              .fill(
                LinearGradient(
                  colors: [Color.white.opacity(0.28), Color.white.opacity(0.06)],
                  startPoint: .topLeading,
                  endPoint: .bottomTrailing)))
          .overlay(Circle().stroke(Color.white.opacity(0.24), lineWidth: 0.8))
          .shadow(color: .black.opacity(0.18), radius: 7, y: 3)

        if isLoading {
          ProgressView()
            .controlSize(.mini)
            .tint(Color(nsColor: .systemBlue))
        } else {
          Image(systemName: "arrow.up")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Color(nsColor: .systemBlue))
        }
      }
      .frame(width: 34, height: 34)
    }
    .buttonStyle(.plain)
    .disabled(isDisabled)
    .opacity(isDisabled && !isLoading ? 0.42 : 1)
    .accessibilityLabel("Archive")
  }
}

private struct DigestMarkdownView: View {
  let source: String

  private var lines: [String] {
    source.components(separatedBy: .newlines)
  }

  var body: some View {
    LazyVStack(alignment: .leading, spacing: 6) {
      ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
          markdownLine(trimmed)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .textSelection(.enabled)
  }

  @ViewBuilder
  private func markdownLine(_ line: String) -> some View {
    if line.hasPrefix("### ") {
      Text(inlineMarkdown(String(line.dropFirst(4))))
        .font(.system(size: 11, weight: .semibold))
        .padding(.top, 2)
    } else if line.hasPrefix("## ") {
      Text(inlineMarkdown(String(line.dropFirst(3))))
        .font(.system(size: 12, weight: .semibold))
        .padding(.top, 4)
    } else if line.hasPrefix("# ") {
      Text(inlineMarkdown(String(line.dropFirst(2))))
        .font(.system(size: 13, weight: .semibold))
        .padding(.top, 4)
    } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text("•").font(.system(size: 11, weight: .semibold))
        Text(inlineMarkdown(String(line.dropFirst(2))))
          .font(.system(size: 11))
      }
    } else {
      Text(inlineMarkdown(line))
        .font(.system(size: 11))
        .lineSpacing(2)
    }
  }

  private func inlineMarkdown(_ source: String) -> AttributedString {
    (try? AttributedString(markdown: source)) ?? AttributedString(source)
  }
}
