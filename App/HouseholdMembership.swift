import CloudKit
import CoreTransferable
import Foundation

/// Identifies a household CloudKit zone and the current user's ownership role.
struct HouseholdMembership: Codable, Equatable, Identifiable, Sendable, Transferable {
  /// Prefix identifying CloudKit zones used for households.
  static let zonePrefix = "apron-buddy-household-"
  /// The household's CloudKit zone name.
  var zoneName: String
  /// The zone owner's CloudKit record name.
  var ownerName: String
  /// Whether the current user owns the household.
  var isOwner: Bool

  /// The zone name used as the membership identifier.
  var id: String { zoneName }
  /// The CloudKit zone identifier assembled from the name and owner.
  var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: zoneName, ownerName: ownerName) }

  /// Returns whether a share belongs to a zone with the household prefix.
  static func matches(_ metadata: CKShare.Metadata) -> Bool {
    metadata.share.recordID.zoneID.zoneName.hasPrefix(zonePrefix)
  }

  static var transferRepresentation: some TransferRepresentation {
    CKShareTransferRepresentation { membership in
      .prepareShare(
        container: CloudKitCookbookStore.container,
        allowedSharingOptions: CKAllowedSharingOptions(
          allowedParticipantPermissionOptions: .readWrite,
          allowedParticipantAccessOptions: .specifiedRecipientsOnly
        )
      ) {
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: membership.zoneID)
        guard let share = try await CloudKitCookbookStore.container.privateCloudDatabase.record(for: id) as? CKShare else {
          throw CloudKitCookbookError.missingShare
        }
        return share
      }
    }
  }
}
