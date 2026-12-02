import Foundation

/// A codable snapshot of an active recipe or meal, its current step, and its timers.
struct CookingSession: Codable, Identifiable {
  /// The current format version for resolved instruction measurements.
  static let measurementFormatVersion = 2
  /// A cooking instruction and its optional resolved measurements.
  struct Step: Codable {
    /// The step's heading.
    var title: String
    /// The original instruction text.
    var instructions: String
    /// The fallback timer duration in minutes.
    var timerMinutes: Int
    /// Instructions with ingredient measurements inserted, when available.
    var measuredInstructions: String? = nil
    var schedule: ScheduledStep? = nil

    /// The first duration mentioned in the instructions, or the fallback duration.
    var defaultTimerSeconds: Double {
      CookingTimeMention.matches(in: instructions).first.map { Double($0.seconds) } ?? Double(timerMinutes) * 60
    }
  }

  struct ScheduledStep: Codable {
    var start: Date
    var station: String
    var duration: Int
    var estimated: Bool
  }

  struct Meal: Codable {
    var slotID: UUID
    var recipeIDs: [UUID]
  }

  /// A scheduled system timer associated with a step.
  struct StepTimer: Codable {
    /// The AlarmKit alarm identifier.
    var id: UUID
    /// The time at which the timer was started.
    var startedAt: Date
    /// The expected end of the timer.
    var endsAt: Date
  }

  /// Ingredient information available for lookup during a session.
  struct Ingredient: Codable {
    /// The ingredient name.
    var name: String
    /// The display-ready measurement.
    var measurement: String
    /// The optional recipe section.
    var section: String?
  }

  /// The session's stable identifier.
  let id: UUID
  /// The source recipe's identifier.
  var recipeID: UUID
  var meal: Meal? = nil
  /// The source household identifier, or nil for the personal library.
  var libraryID: String? = nil
  /// The recipe name captured when the session began.
  var recipeName: String
  /// The number of servings used for measurements.
  var servings: Int
  /// The instructions captured for the session.
  var steps: [Step]
  /// Display-ready ingredient measurements, when available.
  var ingredientMeasurements: [String]? = nil
  /// Ingredient details used for ingredient lookup, when available.
  var ingredientsForLookup: [Ingredient]? = nil
  /// Whether measurements use metric units, when recorded.
  var usesMetricMeasurements: Bool? = nil
  /// Whether step measurements were resolved, when recorded.
  var resolvedStepMeasurements: Bool? = nil
  /// The format version of the resolved step measurements.
  var measurementVersion: Int? = nil
  /// The palette position assigned when this recipe was started.
  var accentIndex: Int? = nil
  /// The zero-based index of the current step.
  var stepIndex = 0
  /// Active timer metadata keyed by step index.
  var timers: [Int: StepTimer] = [:]

  var completedRecipeIDs: [UUID] { meal?.recipeIDs ?? [recipeID] }

  func hasSameSource(as other: Self) -> Bool {
    guard libraryID == other.libraryID else { return false }
    if let meal { return meal.slotID == other.meal?.slotID }
    return other.meal == nil && recipeID == other.recipeID
  }

  /// The current step; the index must be valid for the steps array.
  var step: Step { steps[stepIndex] }

  /// Resolved instructions when their format is current, otherwise the original text.
  var currentInstructions: String {
    if measurementVersion == Self.measurementFormatVersion, let measured = step.measuredInstructions {
      return measured
    }
    return step.instructions
  }

  /// The earliest future timer end, if any.
  var nextTimerEnd: Date? {
    let now = Date.now
    return timers.values.map(\.endsAt).filter { $0 > now }.min()
  }

  /// The current title, or a localized numbered fallback when it is blank.
  var stepTitle: String {
    step.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? String(localized: "Step \(stepIndex + 1)")
      : step.title
  }
}
