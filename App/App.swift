import CloudKit
import SwiftUI
import SwiftData

@main
/// The app entry point, which configures library storage and scene services.
struct AppDefinition: App {
  @State private var modelContainer: ModelContainer?
  @State private var cloudStoreError: String?
  @State private var showsFirstRunWelcome: Bool
  @State private var household = HouseholdLibraryManager()
  @State private var shareError: String?
  @Environment(\.scenePhase) private var scenePhase
#if os(iOS)
  @UIApplicationDelegateAdaptor(CloudKitShareAppDelegate.self) private var appDelegate
#elseif os(macOS)
  @NSApplicationDelegateAdaptor(CloudKitShareAppDelegate.self) private var appDelegate
#endif

  init() {
    _showsFirstRunWelcome = State(initialValue: OnboardingPreference.needsWelcome())
    let schema = Schema([Recipe.self, Cookbook.self, MealPlan.self])
    let cloudConfiguration = ModelConfiguration(
      "Mise",
      schema: schema,
      cloudKitDatabase: .private(CloudKitCookbookStore.containerIdentifier)
    )
    do {
      _modelContainer = State(initialValue: try ModelContainer(for: schema, configurations: [cloudConfiguration]))
      _cloudStoreError = State(initialValue: nil)
    } catch {
      _modelContainer = State(initialValue: nil)
      _cloudStoreError = State(initialValue: error.localizedDescription)
    }
  }

  var body: some Scene {
    WindowGroup {
      Group {
        if let activeContainer = household.isActive ? household.container : modelContainer {
          ContentView()
            .id(household.activeID ?? "personal")
            .modelContainer(activeContainer)
            .sheet(isPresented: $showsFirstRunWelcome, onDismiss: OnboardingPreference.complete) {
              KitchenOnboardingView { showsFirstRunWelcome = false }
            }
        } else {
          ContentUnavailableView(
            "Apron Buddy couldn’t open the recipe library",
            systemImage: "icloud.slash",
            description: Text(cloudStoreError ?? "Check your iCloud account and try opening Apron Buddy again.")
          )
          .padding(32)
        }
      }
      .environment(\.householdLibrary, household)
      .task {
        household.personalContext = modelContainer?.mainContext
        household.restore()
        await acceptPendingShares()
        await ChefTips.listen()
      }
      .task(id: librarySyncKey) {
        guard household.isActive, scenePhase == .active else { return }
        while !Task.isCancelled {
          await household.synchronize()
          try? await Task.sleep(for: .seconds(5))
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: .miseCloudKitShareAccepted)) { _ in
        Task { await acceptPendingShares() }
      }
      .onOpenURL { url in
        guard CloudKitShareArrival.isInvitation(url) else { return }
        Task {
          do {
            CloudKitShareArrival.receive(try await CloudKitCookbookStore.container.shareMetadata(for: url))
          } catch {
            shareError = error.localizedDescription
          }
        }
      }
      .alert("Couldn’t add iCloud share", isPresented: Binding(
        get: { shareError != nil }, set: { if !$0 { shareError = nil } }
      )) { Button("OK", role: .cancel) {} } message: { Text(shareError ?? "") }
    }
#if os(macOS)
    Settings {
      AppSettingsRootView()
        .environment(\.householdLibrary, household)
    }
#endif
  }
  private var librarySyncKey: String {
    "\(household.activeID ?? "personal")-\(scenePhase)"
  }

  @MainActor
  private func acceptPendingShares() async {
    await CloudKitShareArrival.drain { metadata in
      if HouseholdMembership.matches(metadata) {
        await household.accept(metadata)
        shareError = household.errorMessage
        return
      }
      guard metadata.participantRole != .owner else { return }
      guard let context = modelContainer?.mainContext else {
        shareError = cloudStoreError ?? String(localized: "The personal library is unavailable.")
        return
      }
      do {
        if metadata.hierarchicalRootRecordID?.recordName == CloudKitCookbookStore.recipeRootRecordName {
          try await SharedRecipeImporter.accept(metadata, in: context)
        } else {
          try await SharedCookbookImporter.accept(metadata, in: context)
        }
        household.switchLibrary(active: false)
        NotificationCenter.default.post(name: .miseSharedLibraryChanged, object: nil)
      } catch {
        shareError = error.localizedDescription
      }
    }
  }
}
