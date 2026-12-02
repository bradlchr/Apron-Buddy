#if os(iOS)
import ActivityKit
import Foundation

/// Attributes and changing state for a cooking Live Activity.
struct CookingActivityAttributes: ActivityAttributes {
  /// Values updated as the cook progresses through the recipe.
  struct ContentState: Codable, Hashable {
    /// The zero-based current step index.
    var stepIndex: Int
    /// The current step's display title.
    var stepTitle: String
    /// The earliest future timer end, if one exists.
    var nextTimerEnd: Date? = nil
  }

  /// The cooking session associated with the activity.
  var sessionID: UUID
  /// The recipe name shown by the activity.
  var recipeName: String
  /// The total number of recipe steps.
  var stepCount: Int

  /// A deep link to the associated cooking session.
  var url: URL? { URL(string: "apronbuddy://cooking/\(sessionID.uuidString)") }
}
#endif
