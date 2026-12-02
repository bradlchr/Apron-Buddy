import Foundation

/// A codable recipe representation used across process boundaries.
struct SharedRecipeSnapshot: Codable, Hashable, Identifiable, Sendable {
  var id: UUID
  var name: String
  var summary: String
  var userNotes: String
  var category: String
  var servings: Int
  var caloriesPerServing: Int
  var prepMinutes: Int
  var cookMinutes: Int
  var difficulty: String
  var sourceURL: String
  var sourceName: String
  var ingredientsJSON: String
  var stepsJSON: String
  var goodForJSON: String
  var rating: Int
  var isFavorite: Bool
  var createdAt: Date
  var photoData: Data?
}

/// A cookbook name and its recipe names for widgets.
struct SharedCookbookSummary: Codable, Hashable, Identifiable, Sendable {
  /// The cookbook identifier.
  var id: UUID
  /// The cookbook display name.
  var name: String
  /// Names of recipes in the cookbook.
  var recipeNames: [String]
}

/// A widget-ready summary of a planned meal slot.
struct SharedMealPlanEntry: Codable, Hashable, Identifiable, Sendable {
  /// The source slot identifier.
  var id: UUID
  /// The date of the planned meal.
  var date: Date
  /// The meal category's display title.
  var meal: String
  /// The selected recipe identifier, if present.
  var recipeID: UUID?
  /// The resolved recipe name, or an empty string when unavailable.
  var recipeName: String
  /// Whether the meal is skipped.
  var isSkipped: Bool
  /// Whether the meal uses leftovers.
  var isLeftovers: Bool
  /// The planned serving count.
  var servings: Int
}

/// A widget-ready grocery quantity and checked state.
struct SharedGroceryItem: Codable, Hashable, Identifiable, Sendable {
  /// The grocery item identifier.
  var id: UUID
  /// The ingredient name.
  var name: String
  /// The quantity.
  var amount: Double
  /// The quantity's unit.
  var unit: String
  /// The shopping category.
  var category: String
  /// Whether the item is checked off.
  var isChecked: Bool

  /// The formatted quantity and name, or the name alone for a nonpositive amount.
  var displayText: String {
    guard amount > 0 else { return name }
    let quantity = KitchenQuantity.format(amount)
    return "\(quantity)\(unit.isEmpty ? "" : " \(unit)") \(name)"
  }
}

/// A selected plan's widget-ready slots and grocery items.
struct SharedMealPlanSummary: Codable, Hashable, Identifiable, Sendable {
  /// The source plan identifier.
  var id: UUID
  /// The plan's display title.
  var title: String
  /// The plan's start date.
  var startDate: Date
  /// The plan's summarized meal slots.
  var entries: [SharedMealPlanEntry]
  /// The plan's summarized grocery list.
  var groceries: [SharedGroceryItem]
}

/// A point-in-time kitchen snapshot exchanged with widgets through the app group.
struct SharedKitchenSnapshot: Codable, Sendable {
  /// The time at which the snapshot was created.
  var updatedAt: Date
  /// Recipe data included in the snapshot.
  var recipes: [SharedRecipeSnapshot]
  /// Cookbook summaries included in the snapshot.
  var cookbooks: [SharedCookbookSummary]
  /// The selected plan summary, if a plan is available.
  var mealPlan: SharedMealPlanSummary?

  /// A snapshot with no recipes, cookbooks, or plan.
  static var empty: Self {
    Self(updatedAt: .now, recipes: [], cookbooks: [], mealPlan: nil)
  }
}

/// Reads and writes the widget snapshot in the shared app-group container.
enum SharedKitchenSnapshotStore {
  /// The app-group identifier shared by the app and its extensions.
  static let appGroup = "group.app.bitrig.christopherbradley.newproject.shared"
  private static let fileName = "ApronBuddyKitchenSnapshot.json"

  /// Loads the snapshot, returning an empty snapshot if it is unavailable or invalid.
  static func load() -> SharedKitchenSnapshot {
    guard let url = snapshotURL,
          let data = try? Data(contentsOf: url),
          let snapshot = try? JSONDecoder().decode(SharedKitchenSnapshot.self, from: data) else {
      return .empty
    }
    return snapshot
  }

  /// Encodes and atomically writes a snapshot to the shared container.
  /// - Throws: An app-group, encoding, or file-writing error.
  static func save(_ snapshot: SharedKitchenSnapshot) throws {
    guard let url = snapshotURL else { throw SnapshotError.appGroupUnavailable }
    let data = try JSONEncoder().encode(snapshot)
    try data.write(to: url, options: .atomic)
  }

  private static var snapshotURL: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
      .appending(path: fileName)
  }

  /// A failure to access the shared snapshot container.
  enum SnapshotError: LocalizedError {
    /// The app-group container could not be located.
    case appGroupUnavailable
    var errorDescription: String? { "Apron Buddy couldn't access its shared widget data." }
  }
}
