import Foundation

/// A saved meal and the timeline derived from its selected recipes and equipment.
struct PlannedCookingMeal: Identifiable {
  var id: UUID { slot.id }
  var title: String
  var slot: MealPlanSlot
  var setup: MealKitchenSetup
  var recipes: [Recipe]
  var timeline: MealCookingTimeline

  init?(plan: MealPlan, slot: MealPlanSlot, recipes: [Recipe]) {
    guard !slot.isSkipped, !slot.isLeftovers, let setup = slot.kitchenSetup else { return nil }
    self.slot = slot
    self.setup = setup
    title = plan.slots.count == 1 ? plan.title : "\(plan.title) · \(slot.meal.title)"
    self.recipes = slot.recipeIDs.compactMap { id in recipes.first { $0.id == id } }
    timeline = .make(dishes: self.recipes.map(MealCookingTimeline.Dish.init), setup: setup)
  }

  func stepIndices(on date: Date, calendar: Calendar) -> [Int] {
    timeline.entries.indices.filter { calendar.isDate(timeline.entries[$0].start, inSameDayAs: date) }
  }

  func makeSession(libraryID: String?, startingAt stepIndex: Int = 0) -> CookingSession? {
    guard let first = timeline.entries.first, timeline.entries.indices.contains(stepIndex) else { return nil }
    let scheduledIDs = Set(timeline.entries.map(\.dishID))
    let dishes = recipes.filter { scheduledIDs.contains($0.id) }
    var measured: [MealCookingTimeline.Entry.ID: String] = [:]
    var ingredientLines: [String] = []
    var ingredientLookup: [CookingSession.Ingredient] = []
    for recipe in dishes {
      let steps = recipe.steps
      let ingredients = recipe.ingredients
      let instructions = CookingStepMeasurements.baseline(
        ingredients: ingredients, steps: steps.map(\.detail),
        originalServings: recipe.servings, servings: slot.servings, metric: false
      )
      for (step, text) in zip(steps, instructions) {
        measured[.init(dish: recipe.id, step: step.id)] = text
      }
      if !ingredients.isEmpty {
        ingredientLines.append(recipe.name)
        ingredientLines += IngredientFormatter.measurementLines(for: recipe, servings: slot.servings, metric: false)
      }
      ingredientLookup += ingredients.map {
        CookingSession.Ingredient(
          name: IngredientNormalization.groceryName(for: $0),
          measurement: IngredientFormatter.format($0, from: recipe.servings, to: slot.servings, metric: false),
          section: $0.section.map { "\(recipe.name) · \($0)" } ?? recipe.name
        )
      }
    }

    return CookingSession(
      id: UUID(), recipeID: first.dishID, meal: .init(slotID: id, recipeIDs: dishes.map(\.id)),
      libraryID: libraryID, recipeName: title, servings: slot.servings,
      steps: timeline.entries.map { entry in
        .init(
          title: entry.step.title.isEmpty ? entry.dish : "\(entry.dish) · \(entry.step.title)",
          instructions: entry.step.detail, timerMinutes: entry.step.timerMinutes,
          measuredInstructions: measured[entry.id],
          schedule: .init(start: entry.start, station: entry.stationName, duration: entry.duration, estimated: entry.estimated)
        )
      },
      ingredientMeasurements: ingredientLines, ingredientsForLookup: ingredientLookup,
      usesMetricMeasurements: false, resolvedStepMeasurements: true,
      measurementVersion: CookingSession.measurementFormatVersion, stepIndex: stepIndex
    )
  }
}
