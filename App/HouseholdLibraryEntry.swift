import Foundation

/// A codable household synchronization record for a model or grocery item.
enum HouseholdLibraryEntry: Codable {
  case recipe(RecipeRecord)
  case cookbook(CookbookRecord)
  case plan(PlanRecord)
  case grocery(GroceryRecord)

  struct RecipeRecord: Codable {
    var content: SharedRecipeSnapshot
    var cookbookIDs: [UUID]
    var lastCooked: Date?
  }

  struct CookbookRecord: Codable {
    var id: UUID
    var name: String
    var detail: String
    var createdAt: Date
  }

  struct PlanRecord: Codable {
    var id: UUID
    var title: String
    var startDate: Date
    var createdAt: Date
    var slots: [MealPlanSlot]
    var occasion: String
    var constraints: String
    var dailyCalorieTarget: Int
    var peopleEating: Int
    var plansLeftovers: Bool
    var usesCalendar: Bool
  }

  struct GroceryRecord: Codable {
    var planID: UUID
    var item: GroceryListItem
  }

  /// The stable record name derived from the entry's identifiers.
  var key: String {
    switch self {
    case .recipe(let value): "recipe.\(value.content.id)"
    case .cookbook(let value): "book.\(value.id)"
    case .plan(let value): "plan.\(value.id)"
    case .grocery(let value): "grocery.\(value.planID).\(value.item.id)"
    }
  }

  /// The CloudKit record type used for this entry.
  var recordType: String {
    switch self {
    case .recipe, .cookbook: "MiseHouseholdCatalogItem"
    case .plan: "MiseHouseholdPlan"
    case .grocery: "MiseHouseholdGrocery"
    }
  }

  /// The application order, placing parent records before dependent records.
  var order: Int {
    switch self {
    case .cookbook: 0
    case .recipe: 1
    case .plan: 2
    case .grocery: 3
    }
  }

  /// Recipe photo data, or nil for other entry kinds.
  var photo: Data? {
    if case .recipe(let row) = self { return row.content.photoData }
    return nil
  }

  /// Returns a copy with its recipe photo replaced; other entries are unchanged.
  func replacingPhoto(_ photo: Data?) -> Self {
    guard case .recipe(var row) = self else { return self }
    row.content.photoData = photo
    return .recipe(row)
  }
}
