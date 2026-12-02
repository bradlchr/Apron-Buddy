import Foundation

enum OnboardingPreference {
  static let sampleRecipesSeededKey = "mise.hasSeededSampleRecipes"
  private static let completedKey = "apronBuddy.hasCompletedOnboarding"

  static func needsWelcome() -> Bool {
    let preferences = UserDefaults.standard
    if let completed = preferences.object(forKey: completedKey) as? Bool {
      return !completed
    }

    // Older installations already recorded their first library launch.
    let existingInstallation = preferences.bool(forKey: sampleRecipesSeededKey)
    if !existingInstallation && preferences.object(forKey: SiriIntegrationPreference.key) == nil {
      preferences.set(false, forKey: SiriIntegrationPreference.key)
    }
    preferences.set(existingInstallation, forKey: completedKey)
    return !existingInstallation
  }

  static func complete() {
    UserDefaults.standard.set(true, forKey: completedKey)
  }
}
