import SwiftUI
import UniformTypeIdentifiers

/// A PDF byte payload that can be read and exported as a file document.
struct RecipePDFDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.pdf] }
  var data: Data

  init(data: Data) {
    self.data = data
  }

  /// Reads a regular file's contents or throws if the file has no regular contents.
  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
    self.data = data
  }

  /// Wraps the stored PDF bytes for export.
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}
