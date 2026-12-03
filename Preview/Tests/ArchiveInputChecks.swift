import Foundation

@main
struct ArchiveInputChecks {
  static func main() {
    precondition(ArchiveInputPolicy.initialText(fromClipboard: "https://arxiv.org/abs/1234") == "",
      "Archive must never prefill from clipboard")
    precondition(ArchiveInputPolicy.initialText(fromClipboard: "") == "")
    precondition(ArchiveInputPolicy.acceptedPaste(modifiers: [.command], key: "v"))
    precondition(ArchiveInputPolicy.acceptedPaste(modifiers: [.control], key: "V"))
    precondition(ArchiveInputPolicy.acceptedPaste(modifiers: [.command, .control], key: "v"))
    precondition(!ArchiveInputPolicy.acceptedPaste(modifiers: [], key: "v"))
    precondition(!ArchiveInputPolicy.acceptedPaste(modifiers: [.control], key: "c"))
    print("PASS: no Archive prefill, Command-V and Control-V paste recognition")
  }
}
