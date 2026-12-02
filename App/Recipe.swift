import Foundation
import SwiftData

/// An ingredient's quantity, name, optional note, and recipe section.
struct RecipeIngredient: Codable, Identifiable, Hashable, Sendable {
  /// The ingredient's stable identifier.
  var id: UUID = UUID()
  /// The quantity in the specified unit.
  var amount: Double
  /// The measurement unit, or an empty string for a count.
  var unit: String
  /// The ingredient's name.
  var name: String
  /// Preparation or other additional information.
  var note: String = ""
  /// The optional section heading to which this ingredient belongs.
  var section: String? = nil

  /// The amount formatted as a kitchen-friendly quantity.
  var displayAmount: String {
    KitchenQuantity.format(amount)
  }
}

/// Ingredients sharing a section title, in their original order.
struct RecipeIngredientSection: Identifiable {
  /// The trimmed section title; an empty string represents unsectioned ingredients.
  var title: String
  /// The ingredients in this section.
  var ingredients: [RecipeIngredient]
  /// The section title used as its identity.
  var id: String { title }

  /// Groups ingredients by trimmed section title, preserving first-seen section order.
  static func group(_ ingredients: [RecipeIngredient]) -> [Self] {
    var groups: [Self] = []
    for ingredient in ingredients {
      let title = ingredient.section?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      if let index = groups.firstIndex(where: { $0.title == title }) {
        groups[index].ingredients.append(ingredient)
      } else {
        groups.append(.init(title: title, ingredients: [ingredient]))
      }
    }
    return groups
  }
}

/// A recipe instruction with an optional timer duration in minutes.
struct RecipeStep: Codable, Identifiable, Hashable, Sendable {
  /// The step's stable identifier.
  var id: UUID = UUID()
  /// A short heading for the step.
  var title: String
  /// The instructions to perform.
  var detail: String
  /// The suggested timer duration in minutes; zero means no explicit duration.
  var timerMinutes: Int = 0
}

/// An occasion or use for which a recipe is suitable.
enum RecipeGoodFor: String, Codable, CaseIterable, Identifiable, Sendable {
  case quickWeeknight
  case event
  case birthday
  case largeGroups
  case kids
  case mealPrep
  case potluck
  case holiday
  case dateNight

  var id: String { rawValue }

  var title: String {
    switch self {
    case .quickWeeknight: "Quick weeknight"
    case .event: "Event"
    case .birthday: "Birthday"
    case .largeGroups: "Large groups"
    case .kids: "Kid-friendly"
    case .mealPrep: "Meal prep"
    case .potluck: "Potluck"
    case .holiday: "Holiday"
    case .dateNight: "Date night"
    }
  }

  var symbol: String {
    switch self {
    case .quickWeeknight: "clock"
    case .event: "sparkles"
    case .birthday: "birthday.cake"
    case .largeGroups: "person.3"
    case .kids: "figure.and.child.holdinghands"
    case .mealPrep: "takeoutbag.and.cup.and.straw"
    case .potluck: "basket"
    case .holiday: "gift"
    case .dateNight: "heart"
    }
  }
}

/// A persisted recipe and its encoded ingredients, steps, tags, and cookbook membership.
@Model
final class Recipe {
  /// The recipe's stable identifier.
  var id: UUID = UUID()
  /// The recipe's display name.
  var name: String = ""
  /// A short description of the dish.
  var summary: String = ""
  /// Notes entered by the user.
  var userNotes: String = ""
  /// The dish category.
  var category: String = "Dinner"
  /// The number of servings produced.
  var servings: Int = 4
  /// Calories per serving, or zero when unspecified.
  var caloriesPerServing: Int = 0
  /// Preparation time in minutes.
  var prepMinutes: Int = 15
  /// Cooking time in minutes.
  var cookMinutes: Int = 30
  /// The displayed difficulty.
  var difficulty: String = "Easy"
  /// The source URL as a string, when supplied.
  var sourceURL: String = ""
  /// The source's display name.
  var sourceName: String = ""
  /// JSON storage backing the ingredients collection.
  var ingredientsJSON: String = "[]"
  /// JSON storage backing the steps collection.
  var stepsJSON: String = "[]"
  /// JSON storage backing cookbook membership.
  var cookbookIDsJSON: String = "[]"
  /// JSON storage backing occasion tags.
  var goodForJSON: String = "[]"
  /// The user's rating, with zero representing no rating.
  var rating: Int = 0
  /// Whether the recipe is marked as a favorite.
  var isFavorite: Bool = false
  /// Whether this recipe has been shared through CloudKit.
  var isCloudSharedRecipe: Bool = false
  /// Whether this recipe is a copy received through sharing.
  var isSharedRecipeCopy: Bool = false
  /// Whether the recipient can edit this shared recipe.
  var canEditSharedRecipe: Bool = false
  /// The CloudKit zone containing the shared recipe.
  var sharedRecipeZoneName: String = ""
  /// The owner of the shared recipe's CloudKit zone.
  var sharedRecipeOwnerName: String = ""
  /// The date this model was created.
  var createdAt: Date = Date()
  /// The most recently recorded cooking date, if any.
  var lastCooked: Date? = nil
  /// Optional photo data stored externally by SwiftData.
  @Attribute(.externalStorage) var photoData: Data? = nil

  /// Creates a recipe, clamping servings, durations, calories, and rating to valid initial values.
  init(
    name: String,
    summary: String,
    userNotes: String = "",
    category: String,
    servings: Int,
    caloriesPerServing: Int = 0,
    prepMinutes: Int,
    cookMinutes: Int,
    difficulty: String = "Easy",
    ingredients: [RecipeIngredient],
    steps: [RecipeStep],
    sourceURL: String = "",
    sourceName: String = "",
    isFavorite: Bool = false,
    photoData: Data? = nil,
    cookbookIDs: [UUID] = [],
    goodFor: [RecipeGoodFor] = [],
    rating: Int = 0
  ) {
    self.id = UUID()
    self.name = name
    self.summary = summary
    self.userNotes = userNotes
    self.category = category
    self.servings = max(1, servings)
    self.caloriesPerServing = max(0, caloriesPerServing)
    self.prepMinutes = max(0, prepMinutes)
    self.cookMinutes = max(0, cookMinutes)
    self.difficulty = difficulty
    self.ingredientsJSON = Self.encode(ingredients)
    self.stepsJSON = Self.encode(steps)
    self.sourceURL = sourceURL
    self.sourceName = sourceName
    self.isFavorite = isFavorite
    self.createdAt = Date()
    self.photoData = photoData
    self.cookbookIDsJSON = Self.encode(cookbookIDs)
    self.goodForJSON = Self.encode(goodFor)
    self.rating = min(5, max(0, rating))
  }

  /// Ingredients decoded from storage; malformed JSON yields an empty array.
  var ingredients: [RecipeIngredient] {
    get { Self.decode(ingredientsJSON, as: [RecipeIngredient].self) ?? [] }
    set { ingredientsJSON = Self.encode(newValue) }
  }

  /// Steps decoded from storage; malformed JSON yields an empty array.
  var steps: [RecipeStep] {
    get { Self.decode(stepsJSON, as: [RecipeStep].self) ?? [] }
    set { stepsJSON = Self.encode(newValue) }
  }

  /// Identifiers of cookbooks containing this recipe.
  var cookbookIDs: [UUID] {
    get { Self.decode(cookbookIDsJSON, as: [UUID].self) ?? [] }
    set { cookbookIDsJSON = Self.encode(newValue) }
  }

  /// Occasion tags decoded from storage.
  var goodFor: [RecipeGoodFor] {
    get { Self.decode(goodForJSON, as: [RecipeGoodFor].self) ?? [] }
    set { goodForJSON = Self.encode(newValue) }
  }

  /// Saves a cooking date, restoring the previous value if the context save fails.
  /// - Parameters:
  ///   - date: The new cooking date, or nil to clear it.
  ///   - context: The model context to save.
  /// - Throws: The error returned by the context save.
  func saveLastCooked(_ date: Date?, in context: ModelContext) throws {
    let previous = lastCooked
    lastCooked = date
    do {
      try context.save()
    } catch {
      lastCooked = previous
      throw error
    }
  }

  /// Adds a cookbook identifier if it is not already present.
  func add(to cookbookID: UUID) {
    guard !cookbookIDs.contains(cookbookID) else { return }
    cookbookIDs.append(cookbookID)
  }

  /// Removes all occurrences of a cookbook identifier.
  func remove(from cookbookID: UUID) {
    cookbookIDs.removeAll { $0 == cookbookID }
  }

  private static func encode<T: Encodable>(_ value: T) -> String {
    guard let data = try? JSONEncoder().encode(value) else { return "[]" }
    return String(decoding: data, as: UTF8.self)
  }

  private static func decode<T: Decodable>(_ value: String, as type: T.Type) -> T? {
    guard let data = value.data(using: .utf8) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }
}

enum RecipeSamples {
  static func insertIfNeeded(into context: ModelContext, existing: [Recipe]) {
    guard existing.isEmpty else { return }
    samples.forEach(context.insert)
  }

  static var samples: [Recipe] {
    [
      Recipe(
        name: "Lemon herb roast chicken",
        summary: "Crisp skin, soft herbs, and a bright pan sauce for the whole table.",
        category: "Dinner", servings: 4, prepMinutes: 20, cookMinutes: 55,
        difficulty: "Comfortable",
        ingredients: [
          .init(amount: 1, unit: "", name: "whole chicken", note: "about 4 lb"),
          .init(amount: 2, unit: "", name: "lemons"),
          .init(amount: 4, unit: "tbsp", name: "softened butter"),
          .init(amount: 3, unit: "cloves", name: "garlic", note: "finely grated"),
          .init(amount: 1, unit: "tbsp", name: "chopped rosemary"),
          .init(amount: 1, unit: "lb", name: "baby potatoes")
        ],
        steps: [
          .init(title: "Get the oven ready", detail: "Heat the oven to 425°F. Pat the chicken very dry and season generously all over.", timerMinutes: 0),
          .init(title: "Mix the herb butter", detail: "Stir together the softened butter, garlic, rosemary, lemon zest, and a good pinch of salt. Rub under and over the chicken skin.", timerMinutes: 0),
          .init(title: "Roast until golden", detail: "Set the chicken over the potatoes and lemon halves. Roast until the thickest part of the thigh reaches 165°F.", timerMinutes: 55),
          .init(title: "Let it rest", detail: "Move the chicken to a board and rest before carving. Spoon the lemony pan juices over the top.", timerMinutes: 12)
        ], isFavorite: true
      ),
      Recipe(
        name: "Miso butter mushrooms",
        summary: "Deeply savory mushrooms over creamy polenta, finished with scallions.",
        category: "Vegetarian", servings: 2, prepMinutes: 10, cookMinutes: 25,
        difficulty: "Easy",
        ingredients: [
          .init(amount: 1, unit: "lb", name: "mixed mushrooms", note: "torn into bite-size pieces"),
          .init(amount: 2, unit: "tbsp", name: "white miso"),
          .init(amount: 3, unit: "tbsp", name: "butter"),
          .init(amount: 1, unit: "cup", name: "quick-cooking polenta"),
          .init(amount: 2, unit: "", name: "scallions")
        ],
        steps: [
          .init(title: "Start the polenta", detail: "Bring 4 cups of salted water to a simmer. Whisk in polenta and cook, stirring often, until creamy.", timerMinutes: 20),
          .init(title: "Brown the mushrooms", detail: "Cook mushrooms in a hot skillet with a splash of oil. Leave them undisturbed until the first side is deeply golden.", timerMinutes: 6),
          .init(title: "Make the miso butter", detail: "Turn off the heat. Stir in butter and miso with a spoonful of water until glossy. Serve over polenta with sliced scallions.", timerMinutes: 0)
        ], isFavorite: true
      ),
      Recipe(
        name: "Sunday tomato rigatoni",
        summary: "A slow-simmered tomato sauce with basil and a generous snowfall of parmesan.",
        category: "Pasta", servings: 4, prepMinutes: 15, cookMinutes: 40,
        difficulty: "Easy",
        ingredients: [
          .init(amount: 1, unit: "lb", name: "rigatoni"),
          .init(amount: 1, unit: "", name: "yellow onion", note: "finely diced"),
          .init(amount: 3, unit: "cloves", name: "garlic"),
          .init(amount: 28, unit: "oz", name: "whole peeled tomatoes"),
          .init(amount: 0.5, unit: "cup", name: "finely grated parmesan"),
          .init(amount: 1, unit: "bunch", name: "fresh basil")
        ],
        steps: [
          .init(title: "Soften the aromatics", detail: "Cook onion in olive oil with a pinch of salt until translucent. Stir in sliced garlic and cook just until fragrant.", timerMinutes: 8),
          .init(title: "Let the sauce simmer", detail: "Crush in the tomatoes, season well, and simmer gently until thick and glossy. Tear in half the basil.", timerMinutes: 30),
          .init(title: "Bring it together", detail: "Boil rigatoni until just shy of al dente. Toss with the sauce and a splash of pasta water. Finish with parmesan and basil.", timerMinutes: 11)
        ]
      ),
      Recipe(
        name: "Maple oat pancakes",
        summary: "Tender, lacy-edged pancakes made for a slow weekend morning.",
        category: "Breakfast", servings: 4, prepMinutes: 10, cookMinutes: 15,
        difficulty: "Easy",
        ingredients: [
          .init(amount: 1.5, unit: "cup", name: "all-purpose flour"),
          .init(amount: 0.5, unit: "cup", name: "rolled oats"),
          .init(amount: 1.5, unit: "cup", name: "buttermilk"),
          .init(amount: 2, unit: "tbsp", name: "maple syrup"),
          .init(amount: 1, unit: "", name: "egg")
        ],
        steps: [
          .init(title: "Whisk the dry ingredients", detail: "Combine flour, oats, baking powder, and a pinch of salt in a large bowl.", timerMinutes: 0),
          .init(title: "Rest the batter", detail: "Whisk in buttermilk, egg, maple syrup, and melted butter. Let the batter sit while the pan heats.", timerMinutes: 5),
          .init(title: "Cook until bubbly", detail: "Spoon batter into a buttered skillet. Flip when bubbles appear and edges look set; cook the second side until golden.", timerMinutes: 3)
        ]
      )
    ]
  }
}
