import AppKit
import SwiftUI

enum ImportantLinkDockMode: Equatable {
  case compose
  case library
}

extension Notification.Name {
  static let showImportantLinksPopover = Notification.Name("showImportantLinksPopover")
}

struct ImportantLinkDockPopover: View {
  @ObservedObject var model: ImportantLinkPanelModel
  @Binding var mode: ImportantLinkDockMode
  let initialURL: String

  private var pointerOffsetFromBottom: CGFloat? {
    mode == .library ? 39 : nil
  }

  var body: some View {
    content
      .padding(.leading, 10)
      .background(ImportantLinkBubbleSurface(pointerOffsetFromBottom: pointerOffsetFromBottom))
      .clipShape(ImportantLinkBubbleShape(pointerOffsetFromBottom: pointerOffsetFromBottom))
      .overlay(
        ImportantLinkBubbleShape(pointerOffsetFromBottom: pointerOffsetFromBottom)
          .stroke(Color.white.opacity(0.12), lineWidth: 1))
      .shadow(color: .black.opacity(0.28), radius: 20, y: 9)
  }

  @ViewBuilder
  private var content: some View {
    switch mode {
    case .compose:
      ImportantLinkQuickAddView(
        initialURL: initialURL,
        isSaving: model.isSaving,
        message: model.message,
        onArchive: model.archive)
    case .library:
      ImportantLinkArchiveView(
        links: model.links,
        digest: model.digest,
        isSaving: model.isSaving,
        isOrganizing: model.isOrganizing,
        message: model.message,
        initialURL: initialURL,
        showsArchiveForm: false,
        onArchive: model.archive,
        onOrganize: model.organizeNow,
        onOpen: { url in _ = NSWorkspace.shared.open(url) })
    }
  }
}

private struct ImportantLinkQuickAddView: View {
  let initialURL: String
  let isSaving: Bool
  let message: String?
  let onArchive: (String, String) -> Void

  @State private var inputText: String

  init(
    initialURL: String,
    isSaving: Bool,
    message: String?,
    onArchive: @escaping (String, String) -> Void
  ) {
    self.initialURL = initialURL
    self.isSaving = isSaving
    self.message = message
    self.onArchive = onArchive
    _inputText = State(initialValue: initialURL)
  }

  var body: some View {
    HStack(alignment: .center, spacing: 10) {
      TextEditor(text: $inputText)
        .font(.system(size: 13, weight: .regular))
        .lineSpacing(2)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)

      ImportantLinkSendButton(
        isLoading: isSaving,
        isDisabled: isSaving || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ) {
          guard let parsed = ImportantLinkComposerParser.parse(inputText) else {
            onArchive(inputText, "")
            return
          }
          onArchive(parsed.url, parsed.note)
          inputText = ""
      }
      .help("Archive")
    }
    .padding(.horizontal, 11)
    .padding(.vertical, 7)
    .frame(width: 360, height: 62)
  }
}
