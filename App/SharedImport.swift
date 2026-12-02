import Foundation

/// Content transferred from the share extension for subsequent recipe import.
struct SharedImportPayload: Codable, Identifiable {
  /// The payload's identifier.
  var id: UUID = UUID()
  /// Shared text, when supplied.
  var text: String = ""
  /// The original source URL as a string, when supplied.
  var sourceURL: String = ""
  /// The shared file URL as a string, when supplied.
  var fileURL: String = ""
  /// The shared item's suggested title.
  var title: String = ""
}

/// Consumes import payloads supplied by the share extension through the app group.
enum SharedImportQueue {
  /// The app-group identifier used for the incoming import queue.
  static let appGroup = "group.app.bitrig.christopherbradley.newproject.shared"

  private static var queueURL: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
      .appending(path: "IncomingImports.json")
  }

  /// Reads the first queued payload and attempts to remove it from the queue.
  ///
  /// Returns nil when the queue is unavailable, empty, or unreadable. Queue writes
  /// are best effort, so a failed removal can cause the payload to be returned again.
  static func takeNextPending() -> SharedImportPayload? {
    guard let url = queueURL,
          let data = try? Data(contentsOf: url),
          let imports = try? JSONDecoder().decode([SharedImportPayload].self, from: data),
          let next = imports.first else { return nil }
    let remaining = Array(imports.dropFirst())
    if remaining.isEmpty {
      try? FileManager.default.removeItem(at: url)
    } else if let updated = try? JSONEncoder().encode(remaining) {
      try? updated.write(to: url, options: .atomic)
    }
    return next
  }
}
