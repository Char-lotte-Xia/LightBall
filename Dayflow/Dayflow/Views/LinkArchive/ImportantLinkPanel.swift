import AppKit
import Combine
import SwiftUI

@MainActor
final class ImportantLinkPanelModel: ObservableObject {
  @Published private(set) var links: [ImportantLinkItem] = []
  @Published private(set) var digest: ImportantLinkDigest?
  @Published private(set) var isSaving = false
  @Published private(set) var isOrganizing = false
  @Published private(set) var message: String?

  func refresh() {
    Task {
      let snapshot = await Task.detached(priority: .userInitiated) {
        (
          StorageManager.shared.fetchImportantLinks(limit: 30),
          StorageManager.shared.fetchLatestImportantLinkDigest()
        )
      }.value
      links = snapshot.0
      digest = snapshot.1
    }
  }

  func archive(
    rawURL: String,
    note: String,
    field: String = "",
    tags: [String] = []
  ) {
    guard let url = ImportantLinkURLNormalizer.normalize(rawURL) else {
      message = String(localized: "Enter a valid http or https link.")
      return
    }
    guard !isSaving else { return }
    isSaving = true
    message = nil

    Task {
      let fetched = await ImportantLinkContentFetcher.fetch(from: url)
      let stored = await Task.detached(priority: .utility) {
        StorageManager.shared.upsertImportantLink(
          url: url,
          title: fetched.title,
          field: field,
          tags: tags,
          note: note,
          contentExcerpt: fetched.excerpt)
      }.value
      isSaving = false
      guard stored != nil else {
        message = String(localized: "Could not save this link.")
        return
      }
      message = String(localized: "Archived for the next digest.")
      refresh()
    }
  }

  func organizeNow() {
    guard !isOrganizing else { return }
    isOrganizing = true
    message = nil
    Task {
      do {
        digest = try await ImportantLinkDigestScheduler.shared.organizeNow()
        message = String(localized: "Digest updated.")
        refresh()
      } catch {
        message = error.localizedDescription
      }
      isOrganizing = false
    }
  }
}

@MainActor
final class ImportantLinkPanelController {
  static let shared = ImportantLinkPanelController()

  func show() {
    FocusOrbPanelController.shared.show(.archive, main: true)
  }
}
