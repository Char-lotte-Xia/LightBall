import AppKit
import SwiftUI

struct FocusOrbPasteableField: NSViewRepresentable {
  let prompt: String
  @Binding var text: String

  func makeCoordinator() -> Coordinator {
    Coordinator(text: $text)
  }

  func makeNSView(context: Context) -> ArchivePasteTextField {
    let field = ArchivePasteTextField()
    field.placeholderString = prompt
    field.delegate = context.coordinator
    field.onPaste = { value in context.coordinator.update(value) }
    field.font = NSFont.systemFont(ofSize: 12.5)
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.isEditable = true
    field.isSelectable = true
    field.usesSingleLineMode = true
    field.lineBreakMode = .byTruncatingTail
    return field
  }

  func updateNSView(_ nsView: ArchivePasteTextField, context: Context) {
    if nsView.stringValue != text { nsView.stringValue = text }
  }

  final class Coordinator: NSObject, NSTextFieldDelegate {
    private let text: Binding<String>

    init(text: Binding<String>) {
      self.text = text
    }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField else { return }
      text.wrappedValue = field.stringValue
    }

    func update(_ value: String) {
      text.wrappedValue = value
    }
  }
}

final class ArchivePasteTextField: NSTextField {
  var onPaste: ((String) -> Void)?

  override func keyDown(with event: NSEvent) {
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let modifiers: ArchivePasteModifiers = [
      flags.contains(.command) ? .command : [],
      flags.contains(.control) ? .control : []
    ]
    let key = event.charactersIgnoringModifiers ?? ""

    guard ArchiveInputPolicy.acceptedPaste(modifiers: modifiers, key: key),
      let value = NSPasteboard.general.string(forType: .string) else {
      super.keyDown(with: event)
      return
    }

    stringValue = value
    onPaste?(value)
  }
}
