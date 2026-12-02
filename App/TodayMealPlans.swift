import SwiftUI

/// Shows saved meal timelines with steps starting on the current date.
struct TodayMealPlans: View {
  @KitchenPalette private var palette
  @Environment(\.calendar) private var calendar
  @Environment(\.timeZone) private var timeZone

  var plans: [MealPlan]
  var recipes: [Recipe]
  var startCooking: (PlannedCookingMeal, Int) -> Void

  var body: some View {
    let meals = plans.flatMap { plan in
      plan.slots.compactMap { PlannedCookingMeal(plan: plan, slot: $0, recipes: recipes) }
    }
    TimelineView(.everyMinute) { context in
      let today = scheduledToday(meals, date: context.date)
      if !today.isEmpty {
        VStack(alignment: .leading, spacing: 14) {
          Text("Cooking today")
            .font(.title2.weight(.semibold))
            .foregroundStyle(palette.ink)
            .accessibilityAddTraits(.isHeader)
          ForEach(today, id: \.meal.id) { item in
            mealCard(item.meal, steps: item.steps)
          }
        }
      }
    }
  }

  private func scheduledToday(_ meals: [PlannedCookingMeal], date: Date) -> [(meal: PlannedCookingMeal, steps: [Int])] {
    var localCalendar = calendar
    localCalendar.timeZone = timeZone
    return meals.compactMap { meal in
      let steps = meal.stepIndices(on: date, calendar: localCalendar)
      return steps.isEmpty ? nil : (meal, steps)
    }
    .sorted { first, second in
      first.meal.timeline.entries[first.steps[0]].start < second.meal.timeline.entries[second.steps[0]].start
    }
  }

  private func mealCard(_ meal: PlannedCookingMeal, steps: [Int]) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(meal.title)
        .font(.headline)
        .foregroundStyle(palette.ink)
        .accessibilityAddTraits(.isHeader)
      Text(meal.recipes.map(\.name).formatted(.list(type: .and)))
        .font(.subheadline)
        .foregroundStyle(palette.ink)
      if let first = steps.first {
        Text("\(steps.count) \(steps.count == 1 ? "step" : "steps") today · First at \(meal.timeline.entries[first].start.formatted(date: .omitted, time: .shortened))")
          .font(.subheadline)
          .foregroundStyle(.secondary)
        Button {
          startCooking(meal, first)
        } label: {
          Label("Start cooking", systemImage: "play.fill")
            .frame(minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .tint(palette.strongAccent)
        .accessibilityLabel("Start cooking \(meal.title)")
        .padding(.top, 3)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
  }
}
