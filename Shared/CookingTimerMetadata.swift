#if os(iOS)
import AlarmKit
import Foundation

/// Metadata associating a system alarm with a cooking session.
struct CookingTimerMetadata: AlarmMetadata {
  /// The session associated with the alarm.
  var sessionID: UUID
  /// The alarm's display title.
  var title: String

  /// A deep link to the associated cooking session.
  var url: URL? { URL(string: "apronbuddy://cooking/\(sessionID.uuidString)") }
}
#endif
