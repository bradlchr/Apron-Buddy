import Foundation
import SwiftData

/// A persisted cookbook and its CloudKit sharing metadata.
@Model
final class Cookbook {
  /// The cookbook's stable identifier.
  var id: UUID = UUID()
  /// The cookbook's display name.
  var name: String = ""
  /// The cookbook's description.
  var detail: String = ""
  /// The date the cookbook was created.
  var createdAt: Date = Date()
  /// Whether this cookbook has a CloudKit share.
  var isCloudShared: Bool = false
  /// Whether this cookbook was received through sharing.
  var isSharedCopy: Bool = false
  /// Whether the received copy permits edits.
  var canEditSharedCopy: Bool = false
  /// The CloudKit zone containing the shared cookbook.
  var cloudZoneName: String = ""
  /// The owner of the shared cookbook's zone.
  var cloudOwnerName: String = ""

  /// Creates a cookbook with a new identifier and creation date.
  init(name: String, detail: String = "") {
    self.id = UUID()
    self.name = name
    self.detail = detail
    self.createdAt = Date()
  }
}
