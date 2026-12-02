#if os(iOS)
import AppIntents
import Foundation

/// Checks the availability of the app's Siri shortcuts.
struct TestSiriShortcutsIntent: AppIntent {
  static let title: LocalizedStringResource = "Test Siri shortcuts"

  func perform() async throws -> some IntentResult & ProvidesDialog {
    guard SiriIntegrationPreference.isEnabled else { throw RecipeIntentError.siriIntegrationDisabled }
    return .result(dialog: "Apron Buddy shortcuts are enabled. Once you start cooking, ask me to read the current step or start its timer.")
  }
}

/// Reads the current cooking step.
struct ReadCookingStepIntent: AppIntent {
  static let title: LocalizedStringResource = "Read the current cooking step"

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    .result(dialog: try CookingSiri.stepDialog(for: CookingSiri.activeSession()))
  }
}

/// Moves to the next cooking step.
struct NextCookingStepIntent: AppIntent {
  static let title: LocalizedStringResource = "Go to the next cooking step"

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    .result(dialog: try await CookingSiri.move(by: 1, atBoundary: "You’re already on the last step."))
  }
}

/// Moves to the previous cooking step.
struct PreviousCookingStepIntent: AppIntent {
  static let title: LocalizedStringResource = "Go to the previous cooking step"

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    .result(dialog: try await CookingSiri.move(by: -1, atBoundary: "You’re already on the first step."))
  }
}

/// Looks up ingredient measurements in the active cooking session.
struct AskAboutCookingIngredientIntent: AppIntent {
  static let title: LocalizedStringResource = "Ask about a cooking ingredient"

  @Parameter(title: "Ingredient", requestValueDialog: "Which ingredient would you like to check?")
  var ingredient: String

  static var parameterSummary: some ParameterSummary {
    Summary("Check \(\.$ingredient) in the current recipe")
  }

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let session = try CookingSiri.activeSession()
    let amounts = CookingSiri.measurements(for: ingredient, in: session)
    guard !amounts.isEmpty else {
      return .result(dialog: "I couldn’t find \(ingredient) in \(session.recipeName).")
    }
    return .result(dialog: "For \(session.servings) servings of \(session.recipeName), the recipe calls for \(amounts.formatted(.list(type: .and))).")
  }
}

/// Starts the current cooking step's timer.
struct StartCurrentCookingTimerIntent: AppIntent {
  static let title: LocalizedStringResource = "Start this step’s timer"

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let session = try CookingSiri.activeSession()
    let cooking = CookingSessionStore.shared
    if session.timers[session.stepIndex] != nil || cooking.isStartingTimer {
      return .result(dialog: "A timer for this step is already running or starting.")
    }
    let seconds = session.step.defaultTimerSeconds
    guard seconds > 0 else {
      return .result(dialog: "This step doesn’t have a timer.")
    }
    await cooking.startTimer()
    guard cooking.session?.id == session.id, cooking.session?.timers[session.stepIndex] != nil else {
      if let message = cooking.timerMessage {
        return .result(dialog: "\(message)")
      }
      return .result(dialog: "I couldn’t start a timer for this step.")
    }
    return .result(dialog: "Started a \(CookingSiri.spokenDuration(seconds)) timer for \(session.stepTitle).")
  }
}

/// Stops the current cooking step's timer.
struct StopCurrentCookingTimerIntent: AppIntent {
  static let title: LocalizedStringResource = "Stop this step’s timer"

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let session = try CookingSiri.activeSession()
    guard session.timers[session.stepIndex] != nil else {
      return .result(dialog: "There’s no active timer for this step.")
    }
    let cooking = CookingSessionStore.shared
    cooking.stopTimer()
    if let message = cooking.timerMessage {
      return .result(dialog: "\(message)")
    }
    return .result(dialog: "Stopped the timer for \(session.stepTitle).")
  }
}

/// Reports the current cooking timer's status.
struct ReadCookingTimerIntent: AppIntent {
  static let title: LocalizedStringResource = "Check the cooking timer"

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let session = try CookingSiri.activeSession()
    let now = Date.now
    guard let end = session.nextTimerEnd else {
      return .result(dialog: "There’s no cooking timer counting down.")
    }
    let remaining = max(1, end.timeIntervalSince(now).rounded(.up))
    return .result(dialog: "The next cooking timer has \(CookingSiri.spokenDuration(remaining)) left.")
  }
}

private enum CookingSiri {
  @MainActor
  static func activeSession() throws -> CookingSession {
    guard SiriIntegrationPreference.isEnabled else { throw RecipeIntentError.siriIntegrationDisabled }
    let cooking = CookingSessionStore.shared
    cooking.reloadSessionFromStorage()
    guard let session = cooking.session else { throw CookingSiriError.noSession }
    return session
  }

  static func stepDialog(for session: CookingSession) -> IntentDialog {
    "Step \(session.stepIndex + 1) of \(session.steps.count), \(session.stepTitle). \(session.currentInstructions)"
  }

  @MainActor
  static func move(by offset: Int, atBoundary boundary: IntentDialog) async throws -> IntentDialog {
    let session = try activeSession()
    guard session.steps.indices.contains(session.stepIndex + offset) else { return boundary }
    let cooking = CookingSessionStore.shared
    await cooking.move(by: offset, sessionID: session.id, from: session.stepIndex)
    guard let updated = cooking.session, updated.id == session.id else { throw CookingSiriError.noSession }
    return stepDialog(for: updated)
  }

  static func measurements(for ingredient: String, in session: CookingSession) -> [String] {
    let query = words(in: ingredient)
    guard !query.isEmpty else { return [] }

    if let ingredients = session.ingredientsForLookup {
      let exact = ingredients.filter { words(in: $0.name) == query }
      let matches = exact.isEmpty ? ingredients.filter {
        query.isSubset(of: words(in: [$0.name, $0.section ?? ""].joined(separator: " ")))
      } : exact
      return matches.map { ingredient in
        if let section = ingredient.section, !section.isEmpty {
          return String(localized: "\(ingredient.measurement) for \(section)")
        }
        return ingredient.measurement
      }
    }

    return (session.ingredientMeasurements ?? []).filter { line in
      !line.hasSuffix(":") && query.isSubset(of: words(in: line))
    }
  }

  private static func words(in text: String) -> Set<String> {
    let letters = text.split { !$0.isLetter }.joined(separator: " ")
    return Set(IngredientNormalization.key(letters).split(separator: " ").map(String.init))
  }

  static func spokenDuration(_ seconds: Double) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
  }
}

private enum CookingSiriError: Error, CustomLocalizedStringResourceConvertible {
  case noSession

  var localizedStringResource: LocalizedStringResource {
    "Start cooking a recipe in Apron Buddy first."
  }
}
#endif
