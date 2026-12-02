#if os(macOS)
import SwiftUI

struct CookingModeView: View {
  @KitchenPalette private var palette
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var currentStep = 0
  @State private var timerEnd: Date?
  @State private var showsIngredients = false
  @State private var measuredInstructions: [String] = []
  @State private var showsCompletionError = false
  private var recipe: Recipe?
  private var meal: CookingSession?
  private var servings: Int
  private var usesMetric: Bool
  var recordCompletion: () throws -> Void

  init(recipe: Recipe, servings: Int, usesMetric: Bool, recordCompletion: @escaping () throws -> Void) {
    self.recipe = recipe
    self.servings = servings
    self.usesMetric = usesMetric
    self.recordCompletion = recordCompletion
  }

  init(meal: CookingSession, recordCompletion: @escaping () throws -> Void) {
    self.meal = meal
    servings = meal.servings
    usesMetric = meal.usesMetricMeasurements ?? false
    self.recordCompletion = recordCompletion
    _currentStep = State(initialValue: meal.stepIndex)
  }

  private var steps: [CookingSession.Step] {
    meal?.steps ?? recipe?.steps.map { .init(title: $0.title, instructions: $0.detail, timerMinutes: $0.timerMinutes) } ?? []
  }

  private var step: CookingSession.Step? {
    let steps = steps
    guard steps.indices.contains(currentStep) else { return nil }
    return steps[currentStep]
  }

  private var ingredients: [String] {
    if let recipe { return IngredientFormatter.measurementLines(for: recipe, servings: servings, metric: usesMetric) }
    return meal?.ingredientMeasurements ?? []
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text("COOKING MODE")
            .font(.caption.weight(.bold))
            .tracking(1.2)
            .foregroundStyle(palette.accent)
          Text(meal?.recipeName ?? recipe?.name ?? "")
            .font(.headline.weight(.semibold))
            .foregroundStyle(palette.ink)
            .lineLimit(2)
        }
        Spacer()
        Button("Ingredients", systemImage: "list.bullet") { showsIngredients = true }
          .labelStyle(.iconOnly)
          .popover(isPresented: $showsIngredients) {
            CookingIngredientsPeek(ingredients: ingredients)
          }
        Button("Done") { dismiss() }
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(palette.accent)
          .frame(minWidth: 44, minHeight: 44)
      }

      ProgressView(value: Double(currentStep + 1), total: Double(max(1, steps.count)))
        .tint(palette.accent)
        .accessibilityHidden(true)
      Text("STEP \(currentStep + 1) OF \(max(1, steps.count)) · SERVES \(servings)")
        .font(.caption.weight(.bold))
        .tracking(1)
        .foregroundStyle(.secondary)

      if let step {
        VStack(alignment: .leading, spacing: 14) {
          if let schedule = step.schedule, let meal {
            CookingScheduleHeader(schedule: schedule, session: meal, currentStep: currentStep)
          }
          Text(step.title)
            .font(.system(.largeTitle, design: .serif, weight: .semibold))
            .foregroundStyle(palette.ink)
            .accessibilityAddTraits(.isHeader)
          CookingInstructionText(instruction: measuredInstructions.indices.contains(currentStep) ? measuredInstructions[currentStep] : step.measuredInstructions ?? step.instructions) { seconds in
            timerEnd = .now.addingTimeInterval(Double(seconds))
          }
          .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        if defaultTimerSeconds > 0 || timerEnd != nil {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
              timerStatus
              Spacer(minLength: 0)
              timerButton
            }
            VStack(alignment: .leading, spacing: 12) {
              timerStatus
              timerButton
                .frame(maxWidth: .infinity, minHeight: 44)
            }
          }
          .padding(16)
          .background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
        }
      }

      Group {
        if dynamicTypeSize.isAccessibilitySize {
          VStack(spacing: 12) {
            previousStepButton
            nextStepButton
          }
        } else {
          HStack(spacing: 12) {
            previousStepButton
            nextStepButton
          }
        }
      }
      .buttonStyle(.borderedProminent)
      .tint(palette.accent)
    }
    .padding(24)
    .background(palette.paper)
    .task {
      guard let recipe else { return }
      let instructions = recipe.steps.map(\.detail)
      let ingredients = recipe.ingredients
      measuredInstructions = CookingStepMeasurements.baseline(ingredients: ingredients, steps: instructions, originalServings: recipe.servings, servings: servings, metric: usesMetric)
      if let enhanced = await CookingStepMeasurements.enhanced(ingredients: ingredients, steps: instructions, originalServings: recipe.servings, servings: servings, metric: usesMetric), !Task.isCancelled {
        measuredInstructions = enhanced
      }
    }
    .alert("Couldn’t save the last cooked date", isPresented: $showsCompletionError) {
      Button("OK", role: .cancel) { }
    }
  }

  private var timerStatus: some View {
    HStack(spacing: 14) {
      Image(systemName: "timer")
        .font(.title2)
        .foregroundStyle(palette.accent)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text("Step timer")
          .font(.subheadline.weight(.semibold))
        if let timerEnd {
          TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, Int(timerEnd.timeIntervalSince(context.date)))
            Text(remaining == 0 ? "Timer finished" : remaining.formattedTime)
              .font(.subheadline.monospacedDigit())
              .foregroundStyle(remaining == 0 ? palette.warning : .secondary)
          }
        } else {
          Text(Duration.seconds(defaultTimerSeconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
      }
    }
  }

  private var defaultTimerSeconds: Double {
    step?.defaultTimerSeconds ?? 0
  }

  private var timerButton: some View {
    Button(timerEnd == nil ? "Start timer" : "Reset timer") {
      timerEnd = .now.addingTimeInterval(defaultTimerSeconds)
    }
    .buttonStyle(.bordered)
    .tint(palette.accent)
    .frame(minHeight: 44)
    .accessibilityHint(timerEnd == nil ? "Starts a timer for this cooking step." : "Starts the step timer over.")
  }

  private var previousStepButton: some View {
    Button {
      currentStep = max(0, currentStep - 1)
      timerEnd = nil
    } label: {
      Label("Previous", systemImage: "arrow.left")
        .frame(maxWidth: .infinity, minHeight: 50)
    }
    .buttonStyle(.bordered)
    .disabled(currentStep == 0)
  }

  private var nextStepButton: some View {
    Button {
      if currentStep + 1 < steps.count {
        currentStep += 1
        timerEnd = nil
      } else {
        do {
          try recordCompletion()
          dismiss()
        } catch {
          showsCompletionError = true
        }
      }
    } label: {
      Label(currentStep + 1 == steps.count ? "Finish" : "Next step", systemImage: currentStep + 1 == steps.count ? "checkmark" : "arrow.right")
        .labelStyle(.titleAndIcon)
        .frame(maxWidth: .infinity, minHeight: 50)
    }
    .buttonStyle(.borderedProminent)
    .tint(palette.strongAccent)
  }
}

private extension Int {
  var formattedTime: String {
    let minutes = self / 60
    let seconds = self % 60
    return "\(minutes):\(String(format: "%02d", seconds)) remaining"
  }
}
#endif
