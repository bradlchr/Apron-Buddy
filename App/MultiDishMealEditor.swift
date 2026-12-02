import SwiftData
import SwiftUI

/// Creates a meal or assigns several recipes to an existing meal-plan slot.
struct MultiDishMealEditor: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @KitchenPalette private var palette

  var recipes: [Recipe]
  var plan: MealPlan?
  var slot: MealPlanSlot?
  @State private var title: String
  @State private var selection: [UUID]
  @State private var setup: MealKitchenSetup
  @State private var servings: Int
  @State private var search = ""
  @State private var saveError: String?

  init(recipes: [Recipe], plan: MealPlan? = nil, slot: MealPlanSlot? = nil) {
    self.recipes = recipes
    self.plan = plan
    self.slot = slot
    _title = State(initialValue: plan?.title ?? "")
    _selection = State(initialValue: slot?.recipeIDs ?? [])
    let date = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: slot?.date ?? .now) ?? .now
    _setup = State(initialValue: slot?.kitchenSetup ?? MealKitchenSetup(serveAt: date))
    _servings = State(initialValue: max(1, slot?.servings ?? plan?.peopleEating ?? 4))
  }

  private var availableRecipes: [Recipe] {
    recipes.filter { search.isEmpty || $0.name.localizedStandardContains(search) }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  private var dishes: [MealCookingTimeline.Dish] {
    selection.compactMap { id in recipes.first { $0.id == id }.map(MealCookingTimeline.Dish.init) }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Meal") {
          if plan == nil { TextField("Meal name", text: $title) }
          DatePicker("Serve at", selection: $setup.serveAt, displayedComponents: [.date, .hourAndMinute])
          Stepper("Serves \(servings)", value: $servings, in: 1...max(64, servings))
        }
        Section("Kitchen") {
          Stepper("Ovens: \(setup.ovens)", value: $setup.ovens, in: 0...8)
          Stepper("Burners: \(setup.burners)", value: $setup.burners, in: 0...12)
        }
        Section("Recipes") {
          if recipes.isEmpty {
            Text("Add recipes to your library before planning a meal.")
              .foregroundStyle(.secondary)
          } else {
            TextField("Find a recipe", text: $search)
            ForEach(availableRecipes) { recipe in
              Toggle(recipe.name, isOn: selectionBinding(for: recipe.id))
            }
            if availableRecipes.isEmpty { Text("No matching recipes").foregroundStyle(.secondary) }
          }
        }
        if !dishes.isEmpty {
          Section("Cooking timeline") {
            MealCookingTimelineRows(timeline: .make(dishes: dishes, setup: setup), serveAt: setup.serveAt)
          }
        }
      }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      .background(palette.paper)
      .navigationTitle(plan == nil ? "Plan a meal" : "Edit cooking timeline")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", action: save)
            .disabled(dishes.isEmpty || (plan == nil && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        }
      }
      .alert("Couldn’t save the meal", isPresented: Binding(
        get: { saveError != nil },
        set: { if !$0 { saveError = nil } }
      )) { Button("OK", role: .cancel) {} } message: { Text(saveError ?? "") }
    }
    .tint(palette.accent)
    .frame(minWidth: 340, minHeight: 440)
  }

  private func selectionBinding(for id: UUID) -> Binding<Bool> {
    Binding(
      get: { selection.contains(id) },
      set: { selected in
        if selected, !selection.contains(id) {
          selection.append(id)
        } else if !selected {
          selection.removeAll { $0 == id }
        }
      }
    )
  }

  private func save() {
    let recipeIDs = dishes.map(\.id)
    guard let first = recipeIDs.first else { return }
    var saved = slot ?? MealPlanSlot(date: setup.serveAt, meal: .dinner, recipeID: first, servings: servings)
    saved.date = setup.serveAt
    saved.servings = servings
    saved.recipeID = first
    saved.additionalRecipeIDs = Array(recipeIDs.dropFirst())
    saved.kitchenSetup = setup
    do {
      if let plan, let index = plan.slots.firstIndex(where: { $0.id == saved.id }) {
        let oldSlots = plan.slots
        let oldDate = plan.startDate
        plan.slots[index] = saved
        plan.startDate = plan.slots.map(\.date).min() ?? oldDate
        do {
          try modelContext.save()
        } catch {
          plan.slots = oldSlots
          plan.startDate = oldDate
          throw error
        }
      } else {
        let newPlan = MealPlan(title: title.trimmingCharacters(in: .whitespacesAndNewlines), startDate: setup.serveAt,
                               slots: [saved], occasion: "", constraints: "", dailyCalorieTarget: 0,
                               peopleEating: servings, plansLeftovers: false, usesCalendar: false)
        modelContext.insert(newPlan)
        do {
          try modelContext.save()
        } catch {
          modelContext.delete(newPlan)
          throw error
        }
      }
      dismiss()
    } catch {
      saveError = error.localizedDescription
    }
  }
}

struct MealCookingTimelineRows: View {
  @KitchenPalette private var palette
  var timeline: MealCookingTimeline
  var serveAt: Date

  var body: some View {
    if timeline.needsOven { Text("Add an oven to schedule the oven steps.").foregroundStyle(.secondary) }
    if timeline.needsBurner { Text("Add a burner to schedule the stovetop steps.").foregroundStyle(.secondary) }
    if timeline.entries.isEmpty && !timeline.needsOven && !timeline.needsBurner {
      Text("Add instructions to the selected recipes to build a timeline.").foregroundStyle(.secondary)
    }
    ForEach(timeline.entries) { entry in
      VStack(alignment: .leading, spacing: 5) {
        Text(entry.start.formatted(date: .abbreviated, time: .shortened))
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(palette.accent)
        Text(entry.dish + " · " + entry.step.title)
          .font(.headline)
        if !entry.step.detail.isEmpty {
          Text(entry.step.detail).font(.subheadline)
        }
        Text(entry.estimated
          ? "\(entry.stationName) · about \(entry.duration) min"
          : "\(entry.stationName) · \(entry.duration) min")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .accessibilityElement(children: .combine)
    }
    if !timeline.entries.isEmpty {
      Text("Serve at \(serveAt.formatted(date: .abbreviated, time: .shortened))").font(.headline)
      if timeline.entries.contains(where: \.estimated) {
        Text("Estimated times are marked. Review them before cooking.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
  }
}
