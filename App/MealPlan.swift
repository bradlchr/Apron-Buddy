import Foundation
import SwiftData

/// A meal category supported by the planner.
enum PlannedMeal: String, Codable, CaseIterable, Identifiable, Sendable {
  case breakfast
  case lunch
  case dinner

  var id: String { rawValue }

  var title: String {
    switch self {
    case .breakfast: "Breakfast"
    case .lunch: "Lunch"
    case .dinner: "Dinner"
    }
  }

  var symbol: String {
    switch self {
    case .breakfast: "sun.max"
    case .lunch: "sun.horizon"
    case .dinner: "moon.stars"
    }
  }
}

/// A planned meal, including its recipe, portions, and skipped or leftovers state.
struct MealPlanSlot: Codable, Hashable, Identifiable, Sendable {
  /// The slot's stable identifier.
  var id: UUID = UUID()
  /// The date of the meal.
  var date: Date
  /// The kind of meal planned.
  var meal: PlannedMeal
  /// The selected recipe's identifier, if one is assigned.
  var recipeID: UUID?
  var additionalRecipeIDs: [UUID] = []
  var kitchenSetup: MealKitchenSetup?
  /// The planned number of servings.
  var servings: Int
  /// A note displayed with the slot.
  var note: String = ""
  /// Whether this meal is skipped.
  var isSkipped: Bool = false
  /// Whether this meal uses portions prepared for an earlier slot.
  var isLeftovers: Bool = false

  var recipeIDs: [UUID] {
    var seen: Set<UUID> = []
    return ([recipeID].compactMap { $0 } + additionalRecipeIDs).filter { seen.insert($0).inserted }
  }

  private enum CodingKeys: String, CodingKey {
    case id, date, meal, recipeID, additionalRecipeIDs, kitchenSetup, servings, note, isSkipped, isLeftovers
  }

  init(
    id: UUID = UUID(),
    date: Date,
    meal: PlannedMeal,
    recipeID: UUID?,
    servings: Int,
    note: String = "",
    isSkipped: Bool = false,
    isLeftovers: Bool = false
  ) {
    self.id = id
    self.date = date
    self.meal = meal
    self.recipeID = recipeID
    self.servings = servings
    self.note = note
    self.isSkipped = isSkipped
    self.isLeftovers = isLeftovers
  }

  /// Decodes a slot, supplying defaults for fields absent in older data.
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
    date = try values.decode(Date.self, forKey: .date)
    meal = try values.decode(PlannedMeal.self, forKey: .meal)
    recipeID = try values.decodeIfPresent(UUID.self, forKey: .recipeID)
    additionalRecipeIDs = try values.decodeIfPresent([UUID].self, forKey: .additionalRecipeIDs) ?? []
    kitchenSetup = try values.decodeIfPresent(MealKitchenSetup.self, forKey: .kitchenSetup)
    servings = try values.decodeIfPresent(Int.self, forKey: .servings) ?? 1
    note = try values.decodeIfPresent(String.self, forKey: .note) ?? ""
    isSkipped = try values.decodeIfPresent(Bool.self, forKey: .isSkipped) ?? false
    isLeftovers = try values.decodeIfPresent(Bool.self, forKey: .isLeftovers) ?? false
  }

  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(id, forKey: .id)
    try values.encode(date, forKey: .date)
    try values.encode(meal, forKey: .meal)
    try values.encodeIfPresent(recipeID, forKey: .recipeID)
    if !additionalRecipeIDs.isEmpty { try values.encode(additionalRecipeIDs, forKey: .additionalRecipeIDs) }
    try values.encodeIfPresent(kitchenSetup, forKey: .kitchenSetup)
    try values.encode(servings, forKey: .servings)
    try values.encode(note, forKey: .note)
    try values.encode(isSkipped, forKey: .isSkipped)
    try values.encode(isLeftovers, forKey: .isLeftovers)
  }
}

/// A categorized grocery quantity and its checked state.
struct GroceryListItem: Codable, Hashable, Identifiable, Sendable {
  /// The item's stable identifier.
  var id: UUID = UUID()
  /// The ingredient's display name.
  var name: String
  /// The quantity to purchase.
  var amount: Double
  /// The unit of the quantity.
  var unit: String
  /// The shopping category used for grouping.
  var category: String
  /// Whether the item has been checked off.
  var isChecked: Bool = false

  /// A formatted quantity and name, or just the name for a nonpositive amount.
  var displayText: String {
    guard amount > 0 else { return name }
    let quantity = KitchenQuantity.format(amount)
    let unitText = unit.isEmpty ? "" : " \(KitchenQuantity.unitLabel(unit, amount: amount))"
    return "\(quantity)\(unitText) \(name)"
  }
}

/// A persisted meal plan with JSON-encoded slots and grocery items.
@Model
final class MealPlan {
  /// The plan's stable identifier.
  var id: UUID = UUID()
  /// The plan's display title.
  var title: String = ""
  /// The first date of the plan.
  var startDate: Date = Date()
  /// The date the plan was created.
  var createdAt: Date = Date()
  /// JSON storage backing the slots collection.
  var slotsJSON: String = "[]"
  /// JSON storage backing the grocery list.
  var groceryItemsJSON: String = "[]"
  /// The occasion considered during planning.
  var occasion: String = ""
  /// User-supplied planning constraints.
  var constraints: String = ""
  /// The daily calorie target, or zero when unspecified.
  var dailyCalorieTarget: Int = 0
  /// The number of people eating.
  var peopleEating: Int = 4
  /// Whether planning accounts for leftovers.
  var plansLeftovers: Bool = false
  /// Whether calendar context was requested.
  var usesCalendar: Bool = false
  /// The selected Reminders list identifier, when configured.
  var reminderListID: String = ""
  /// The selected Reminders list's display name.
  var reminderListName: String = ""

  init(
    title: String,
    startDate: Date,
    slots: [MealPlanSlot],
    occasion: String,
    constraints: String,
    dailyCalorieTarget: Int,
    peopleEating: Int,
    plansLeftovers: Bool,
    usesCalendar: Bool
  ) {
    self.id = UUID()
    self.title = title
    self.startDate = startDate
    self.createdAt = .now
    self.slotsJSON = Self.encode(slots)
    self.groceryItemsJSON = "[]"
    self.occasion = occasion
    self.constraints = constraints
    self.dailyCalorieTarget = max(0, dailyCalorieTarget)
    self.peopleEating = max(1, peopleEating)
    self.plansLeftovers = plansLeftovers
    self.usesCalendar = usesCalendar
  }

  /// The plan's slots, or an empty array if the stored JSON cannot be decoded.
  var slots: [MealPlanSlot] {
    get { Self.decode(slotsJSON, as: [MealPlanSlot].self) ?? [] }
    set { slotsJSON = Self.encode(newValue) }
  }

  /// The saved grocery list, or an empty array if the stored JSON cannot be decoded.
  var groceryItems: [GroceryListItem] {
    get { Self.decode(groceryItemsJSON, as: [GroceryListItem].self) ?? [] }
    set { groceryItemsJSON = Self.encode(newValue) }
  }

  private static func encode<Value: Encodable>(_ value: Value) -> String {
    guard let data = try? JSONEncoder().encode(value) else { return "[]" }
    return String(decoding: data, as: UTF8.self)
  }

  private static func decode<Value: Decodable>(_ value: String, as type: Value.Type) -> Value? {
    guard let data = value.data(using: .utf8) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }
}
