import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import CloudKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

private enum AppDestination: String, CaseIterable, Identifiable {
  case today
  case recipes
  case cookbooks
  case favorites
  case mealPlans
  case sharedWithMe
  case search

  static let sidebarSections = allCases.filter {
    #if os(iOS)
    $0 != .search && $0 != .sharedWithMe
    #else
    $0 != .search
    #endif
  }

  var id: String { rawValue }
  var title: String {
    switch self {
    case .today: "Today"
    case .recipes: "My recipes"
    case .cookbooks: "Cookbooks"
    case .favorites: "Favorites"
    case .mealPlans: "Meal plans"
    case .sharedWithMe: "Shared with me"
    case .search: "Search"
    }
  }
  var symbol: String {
    switch self {
    case .today: "sun.max"
    case .recipes: "book.closed"
    case .cookbooks: "books.vertical"
    case .favorites: "heart"
    case .mealPlans: "calendar"
    case .sharedWithMe: "person.2"
    case .search: "magnifyingglass"
    }
  }
}

/// The main navigation and library interface.
struct ContentView: View {
  @KitchenPalette private var palette
  @Environment(\.modelContext) private var modelContext
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.householdLibrary) private var householdLibrary
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Query(sort: \Recipe.createdAt, order: .reverse) private var recipes: [Recipe]
  @Query(sort: \Cookbook.createdAt, order: .forward) private var cookbooks: [Cookbook]
  @Query(sort: \MealPlan.startDate, order: .reverse) private var mealPlans: [MealPlan]
  @AppStorage(OnboardingPreference.sampleRecipesSeededKey) private var hasSeededSampleRecipes = false
  @State private var destination: AppDestination = .today
  @State private var sidebarSelection: AppDestination? = .today
  @State private var selectedRecipe: Recipe?
  @State private var editsFeaturedCookingDate: Recipe?
  @State private var selectedCookbook: Cookbook?
  @State private var isImportPresented = false
  @State private var pendingImport: SharedImportPayload?
  @State private var openPlanID: UUID?
  @State private var shouldOpenGroceries = false
  #if os(iOS)
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var cookingTransition
  @State private var recipesPath: [AppDestination] = []
  @State private var cooking = CookingSessionStore.shared
  @State private var isPad = false
  @State private var isCookingPresented = false
  @State private var cookingTransitionSource: UUID?
  @State private var opensCookingAfterDismissal = false
  @State private var recipeSearchText = ""
  @State private var isRecipeSearchPresented = false
  #else
  @State private var mealCookingSession: CookingSession?
  #endif
  @State private var searchText = ""
  @State private var cloudSyncStatus = "Checking iCloud…"
  @State private var cloudSyncError: String?
  @State private var isCloudStatusPresented = false
  @State private var selectedCategory = "All"
  @State private var selectedGoodFor: RecipeGoodFor?
  @State private var minimumRating = 0
  @State private var favoritesOnly = false
  @State private var pantryIngredients: Set<String> = []
  @State private var showsPantry = false

  private func selectDestination(_ requested: AppDestination) {
    #if os(iOS)
    let value: AppDestination = requested == .sharedWithMe ? .recipes : requested
    if requested == .sharedWithMe {
      recipesPath = [.sharedWithMe]
    }
    #else
    let value = requested
    #endif
    if value != .mealPlans || destination == value {
      openPlanID = nil
      shouldOpenGroceries = false
    }
    destination = value
    if value != .search { sidebarSelection = value }
    #if os(iOS)
    isRecipeSearchPresented = value == .search && isPhoneLayout
    #endif
  }

  private var visibleRecipes: [Recipe] {
    var values = switch destination {
    case .today, .recipes: recipes
    case .cookbooks: recipes
    case .favorites: recipes.filter(\.isFavorite)
    case .mealPlans: recipes
    case .sharedWithMe: recipes.filter(\.isSharedRecipeCopy)
    case .search: recipes
    }
    if destination == .recipes {
      if favoritesOnly { values = values.filter(\.isFavorite) }
      if !pantryIngredients.isEmpty {
        values = values.filter { recipe in
          let available = Set(recipe.ingredients.map { IngredientNormalization.key(IngredientNormalization.groceryName(for: $0)) })
          return pantryIngredients.isSubset(of: available)
        }
      }
      if selectedCategory != "All" {
        values = values.filter { $0.category == selectedCategory }
      }
      if let selectedGoodFor {
        values = values.filter { $0.goodFor.contains(selectedGoodFor) }
      }
      if minimumRating > 0 {
        values = values.filter { $0.rating >= minimumRating }
      }
    }
    return isPhoneLayout ? values : matchingRecipes(values, query: searchText)
  }

  private func matchingRecipes(_ recipes: [Recipe], query: String) -> [Recipe] {
    guard !query.isEmpty else { return recipes }
    return recipes.filter { recipe in
      recipe.name.localizedCaseInsensitiveContains(query)
        || recipe.category.localizedCaseInsensitiveContains(query)
        || recipe.summary.localizedCaseInsensitiveContains(query)
        || recipe.ingredients.contains { $0.name.localizedCaseInsensitiveContains(query) }
    }
  }

  private var isPhoneLayout: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  #if os(iOS)
  private var activeCookingSessions: [CookingSession] {
    cooking.sessions.filter { $0.libraryID == householdLibrary?.activeID }
  }

  private var hasCookingAccessory: Bool { !activeCookingSessions.isEmpty }

  @ViewBuilder
  private var phoneNavigation: some View {
    let usesTabAccessory = !isPad && hasCookingAccessory
    let minimizeBehavior: TabBarMinimizeBehavior = usesTabAccessory ? .onScrollDown : .never
    if #available(iOS 26.1, *) {
      phoneTabs
        .tabViewBottomAccessory(isEnabled: usesTabAccessory) { cookingAccessory }
        .tabBarMinimizeBehavior(minimizeBehavior)
    } else {
      phoneTabs
        .tabViewBottomAccessory { if usesTabAccessory { cookingAccessory } }
        .tabBarMinimizeBehavior(minimizeBehavior)
    }
  }

  private var phoneTabs: some View {
    TabView(selection: phoneTabSelection) {
      Tab("Today", systemImage: AppDestination.today.symbol, value: .today) {
        NavigationStack {
          todayView
            .toolbar { CloudStatusToolbar(status: cloudSyncStatus, action: checkCloudStatus) }
        }
      }

      Tab("Recipes", systemImage: AppDestination.recipes.symbol, value: .recipes) {
        recipesNavigation
      }

      Tab("Books", systemImage: AppDestination.cookbooks.symbol, value: .cookbooks) {
        CookbooksView(recipes: recipes, cloudSyncStatus: cloudSyncStatus, onCloudSyncAction: checkCloudStatus)
      }

      Tab("Plans", systemImage: AppDestination.mealPlans.symbol, value: .mealPlans) {
        MealPlansView(
          recipes: recipes,
          searchText: "",
          openPlanID: openPlanID,
          openGroceries: shouldOpenGroceries,
          onStartCooking: { startCooking($0) },
          cloudSyncStatus: cloudSyncStatus,
          onCloudSyncAction: checkCloudStatus
        )
      }

      Tab("Search", systemImage: AppDestination.search.symbol, value: .search, role: recipeSearchRole) {
        NavigationStack {
          recipeSearchContent(query: recipeSearchText)
        }
        .searchable(
          text: $recipeSearchText,
          isPresented: $isRecipeSearchPresented,
          placement: .navigationBarDrawer(displayMode: .always),
          prompt: "Recipe name or ingredient"
        )
      }
    }
  }

  private func activeCookingIngredients(for session: CookingSession) -> [String] {
    guard session.meal == nil, session.ingredientMeasurements == nil,
          let recipe = recipes.first(where: { $0.id == session.recipeID }) else { return [] }
    return IngredientFormatter.measurementLines(for: recipe, servings: session.servings, metric: session.usesMetricMeasurements ?? false)
  }

  private func prepareCookingMeasurements() async {
    guard hasCookingAccessory, let session = cooking.session, session.meal == nil,
          session.resolvedStepMeasurements != true || session.measurementVersion != CookingSession.measurementFormatVersion,
          let recipe = recipes.first(where: { $0.id == session.recipeID }) else { return }
    let ingredients = recipe.ingredients
    let instructions = session.steps.map(\.instructions)
    let originalServings = recipe.servings
    let metric = session.usesMetricMeasurements ?? false
    let baseline = CookingStepMeasurements.baseline(ingredients: ingredients, steps: instructions,
                                                    originalServings: originalServings, servings: session.servings, metric: metric)
    cooking.setStepMeasurements(baseline, for: session.id, resolved: false)
    let enhanced = await CookingStepMeasurements.enhanced(ingredients: ingredients, steps: instructions,
                                                        originalServings: originalServings, servings: session.servings, metric: metric)
    if !Task.isCancelled {
      cooking.setStepMeasurements(enhanced ?? baseline, for: session.id, resolved: true)
    }
  }

  @ViewBuilder
  private var cookingAccessory: some View {
    let sessions = activeCookingSessions
    if sessions.count == 1, let session = sessions.first {
      cookingBubble(session)
    } else if !sessions.isEmpty {
      ScrollView(.horizontal) {
        GlassEffectContainer(spacing: 8) {
          HStack(spacing: 8) {
            ForEach(sessions) { session in
              cookingBubble(session, usesCompactLabel: true)
                .frame(width: 168, height: 46)
            }
          }
          .padding(.horizontal, 4)
        }
      }
      .scrollIndicators(.hidden)
      .frame(height: 48)
    }
  }

  private func cookingBubble(_ session: CookingSession, usesCompactLabel: Bool = false) -> some View {
    CookingAccessory(session: session, usesCompactLabel: usesCompactLabel) {
      cookingTransitionSource = session.id
      cooking.requestPresentation(for: session.id)
    }
    .matchedTransitionSource(id: session.id, in: cookingTransition) { source in
      source.clipShape(RoundedRectangle(cornerRadius: 26))
    }
  }

  @ViewBuilder
  private func cookingPages(usesKitchenLayout: Bool) -> some View {
    let sessions = activeCookingSessions
    if sessions.count == 1, let session = sessions.first {
      cookingPage(session, usesKitchenLayout: usesKitchenLayout)
    } else if let first = sessions.first {
      let selection = Binding(
        get: { cooking.selectedID ?? first.id },
        set: { cooking.select($0) }
      )
      VStack(spacing: 0) {
        ScrollView(.horizontal) {
          HStack(spacing: 8) {
            ForEach(sessions) { session in
              Button(session.recipeName) { cooking.select(session.id) }
                .buttonStyle(.bordered)
                .tint(session.glassTint(primary: palette.strongAccent))
                .foregroundStyle(cooking.selectedID == session.id ? palette.ink : Color.secondary)
                .accessibilityAddTraits(cooking.selectedID == session.id ? .isSelected : [])
                .fixedSize()
            }
          }
          .padding(.horizontal, 20)
          .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .padding(.top, usesKitchenLayout ? 0 : 10)
        .background(palette.surface)
        TabView(selection: selection) {
          ForEach(sessions) { session in
            cookingPage(session, usesKitchenLayout: usesKitchenLayout)
              .tag(session.id)
          }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
      }
    }
  }

  private func cookingPage(_ session: CookingSession, usesKitchenLayout: Bool) -> some View {
    CookingSheet(cooking: cooking, sessionID: session.id, fallbackIngredients: activeCookingIngredients(for: session),
                 usesKitchenLayout: usesKitchenLayout, recordCompletion: recordCookingCompletion)
      .id(session.id)
  }

  @ViewBuilder
  private var cookingSheet: some View {
    let sheet = cookingPages(usesKitchenLayout: false)
    if let source = cookingTransitionSource, !reduceMotion {
      sheet.navigationTransition(.zoom(sourceID: source, in: cookingTransition))
    } else {
      sheet
    }
  }

  private func cookingPresentation(onPad: Bool) -> Binding<Bool> {
    Binding(
      get: { isPad == onPad && isCookingPresented },
      set: { if isPad == onPad { isCookingPresented = $0 } }
    )
  }

  private func openCooking() {
    guard hasCookingAccessory else { return }
    if selectedRecipe != nil || selectedCookbook != nil {
      opensCookingAfterDismissal = true
      selectedRecipe = nil
      selectedCookbook = nil
    } else {
      isCookingPresented = true
    }
  }
  #endif

  private func startCooking(_ meal: PlannedCookingMeal, startingAt index: Int = 0) {
    #if os(iOS)
    if let existing = activeCookingSessions.first(where: { $0.meal?.slotID == meal.id }) {
      cooking.requestPresentation(for: existing.id)
      return
    }
    #endif
    guard let session = meal.makeSession(libraryID: householdLibrary?.activeID, startingAt: index) else { return }
    #if os(iOS)
    cooking.start(session)
    #else
    mealCookingSession = session
    #endif
  }

  private func recordCookingCompletion(_ recipeIDs: [UUID]) throws {
    let ids = Set(recipeIDs)
    let previousDates = recipes.filter { ids.contains($0.id) }.map { ($0, $0.lastCooked) }
    guard !previousDates.isEmpty else { return }
    let now = Date.now
    for (recipe, _) in previousDates { recipe.lastCooked = now }
    do {
      try modelContext.save()
    } catch {
      for (recipe, previousDate) in previousDates { recipe.lastCooked = previousDate }
      throw error
    }
  }

  private func presentCookingAfterDismissal() {
    #if os(iOS)
    if opensCookingAfterDismissal {
      opensCookingAfterDismissal = false
      isCookingPresented = cooking.session != nil
    }
    #endif
  }

  #if os(iOS)
  private var recipeSearchRole: TabRole {
    if #available(iOS 27.0, *) {
      return .prominent
    }
    return .search
  }

  private var phoneTabSelection: Binding<AppDestination> {
    Binding(
      get: { destination == .favorites ? .recipes : destination },
      set: { selectDestination($0) }
    )
  }

  private var recipesNavigation: some View {
    NavigationStack(path: $recipesPath) {
      recipeLibrary
        .toolbar {
          if isPhoneLayout {
            CloudStatusToolbar(status: cloudSyncStatus, action: checkCloudStatus)
          }
        }
        .navigationDestination(for: AppDestination.self) { item in
          if item == .sharedWithMe {
            SharedWithMeView(
              recipes: recipes,
              cookbooks: cookbooks,
              wrapsNavigationStack: false,
              cloudSyncStatus: isPhoneLayout ? cloudSyncStatus : nil,
              onCloudSyncAction: checkCloudStatus
            )
          }
        }
    }
  }
  #endif

  private func recipeSearchContent(query: String) -> some View {
    let results = matchingRecipes(recipes, query: query)
    return Group {
      if results.isEmpty {
        ContentUnavailableView(
          query.isEmpty ? "No recipes yet" : "No matching recipes",
          systemImage: "magnifyingglass",
          description: Text(query.isEmpty ? "Import a recipe to start searching your kitchen." : "Try a different recipe name or ingredient.")
        )
      } else {
        List {
          ForEach(results) { recipe in
            Button {
              selectedRecipe = recipe
            } label: {
              HStack(spacing: 12) {
                Image(systemName: "fork.knife")
                  .foregroundStyle(palette.accent)
                  .frame(width: 38, height: 38)
                  .background(palette.softAccent, in: RoundedRectangle(cornerRadius: 11))
                  .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                  Text(recipe.name)
                    .font(.headline)
                    .foregroundStyle(palette.ink)
                  Text(recipe.category)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                if recipe.isFavorite {
                  Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityLabel("Favorite")
                }
              }
              .padding(.vertical, 3)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(palette.surface)
          }
        }
        .scrollContentBackground(.hidden)
        .background(palette.paper)
      }
    }
    .navigationTitle("Search")
    .toolbar { CloudStatusToolbar(status: cloudSyncStatus, action: checkCloudStatus) }
  }

  private func checkCloudStatus() {
    isCloudStatusPresented = true
    Task { await refreshCloudSync() }
  }

  private var recipeCategories: [String] {
    Array(Set(recipes.map(\.category))).sorted()
  }

  var body: some View {
    Group {
      #if os(iOS)
      if isPhoneLayout {
        phoneNavigation
      } else {
        splitNavigation
          .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isPad && hasCookingAccessory {
              cookingAccessory
                .frame(maxWidth: 520)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
          }
      }
      #else
      splitNavigation
      #endif
    }
    .tint(palette.accent)
    #if os(iOS)
    .background(CookingWindowDeviceReader(isPad: $isPad))
    .overlay {
      if isPad, hasCookingAccessory {
        FloatingCookingWindow(
          cooking: cooking,
          sessions: activeCookingSessions,
          bottomClearance: isPhoneLayout ? 68 : 0,
          openFullCooking: { cooking.requestPresentation() },
          recordCompletion: recordCookingCompletion
        )
        .accessibilityHidden(isCookingPresented)
      }
    }
    #endif
    .sheet(isPresented: $isImportPresented, onDismiss: {
      pendingImport = nil
      DispatchQueue.main.async { receiveSharedImports() }
      Task { await refreshCloudSync() }
    }) {
      ImportRecipeView(importItem: pendingImport)
        .frame(minWidth: 360, minHeight: 520)
    }
    .sheet(isPresented: $showsPantry) {
      PantryFilterView(options: pantryOptions, selected: $pantryIngredients)
    }
    .sheet(item: $selectedRecipe, onDismiss: presentCookingAfterDismissal) { recipe in
      RecipeDetailView(recipe: recipe)
    }
    .sheet(item: $editsFeaturedCookingDate) { recipe in
      RecipeCookingDateEditor(recipe: recipe)
    }
    .sheet(item: $selectedCookbook, onDismiss: presentCookingAfterDismissal) { cookbook in
      NavigationStack {
        CookbookDetailView(cookbook: cookbook, recipes: recipes)
      }
    }
    #if os(iOS)
    .sheet(isPresented: cookingPresentation(onPad: false), onDismiss: { cookingTransitionSource = nil }) {
      cookingSheet
        .presentationDetents([.large])
        .presentationSizing(.page)
        .presentationDragIndicator(.visible)
        .presentationBackground(palette.paper)
    }
    .fullScreenCover(isPresented: cookingPresentation(onPad: true)) {
      cookingPages(usesKitchenLayout: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .presentationBackground(palette.paper)
    }
    .onChange(of: cooking.presentationRequest) { openCooking() }
    .onAppear { cooking.focusLibrary(householdLibrary?.activeID) }
    .task(id: hasCookingAccessory ? cooking.session?.id : nil) { await prepareCookingMeasurements() }
    .task { await cooking.observeTimers() }
    #else
    .sheet(item: $mealCookingSession) { session in
      CookingModeView(meal: session) { try recordCookingCompletion(session.completedRecipeIDs) }
        .frame(minWidth: 480, minHeight: 510)
    }
    #endif
    .sheet(isPresented: $isCloudStatusPresented) {
      CloudSyncStatusView(status: cloudSyncStatus) {
        Task { await refreshCloudSync() }
      }
    }
    .task {
      if householdLibrary?.isActive != true && !hasSeededSampleRecipes {
        RecipeSamples.insertIfNeeded(into: modelContext, existing: recipes)
        hasSeededSampleRecipes = true
      }
      try? modelContext.save()
      WatchCookingBridge.activate()
      receiveSharedImports()
      await refreshCloudSync()
    }
    .task(id: WidgetSnapshotPublisher.changeKey(recipes: recipes, cookbooks: cookbooks, plans: mealPlans)) {
      WidgetSnapshotPublisher.publish(recipes: recipes, cookbooks: cookbooks, plans: mealPlans)
    }
    .task(id: RecipeDeduplicator.changeKey(for: recipes)) {
      guard householdLibrary?.isActive != true, !recipes.isEmpty else { return }
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled else { return }
      RecipeDeduplicator.removeExactDuplicates(in: modelContext)
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        #if os(iOS)
        cooking.reloadSessionFromStorage()
        #endif
        receiveSharedImports()
        Task { await refreshCloudSync() }
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .miseSharedLibraryChanged)) { _ in
      selectDestination(.sharedWithMe)
    }
    .onOpenURL(perform: handleOpenURL)
    .alert("iCloud sharing", isPresented: Binding(
      get: { cloudSyncError != nil },
      set: { if !$0 { cloudSyncError = nil } }
    )) {
      Button("OK", role: .cancel) { cloudSyncError = nil }
    } message: {
      Text(cloudSyncError ?? "Try again when you’re online.")
    }
  }

  private var splitNavigation: some View {
    NavigationSplitView {
      List(selection: Binding<AppDestination?>(
        get: { sidebarSelection },
        set: { newValue in
          sidebarSelection = newValue
          if let newValue { selectDestination(newValue) }
        }
      )) {
        Section("YOUR KITCHEN") {
          ForEach(AppDestination.sidebarSections) { item in
            Label(item.title, systemImage: item.symbol)
              .tag(item)
          }
        }

        Section {
          Button {
            isImportPresented = true
          } label: {
            Label("Import a recipe", systemImage: "arrow.down.document")
          }
          .buttonStyle(.plain)

          #if os(iOS)
          Button("Settings", systemImage: "gearshape", action: checkCloudStatus)
            .buttonStyle(.plain)
          #endif
        }
      }
      .listStyle(.sidebar)
      .navigationTitle("Apron Buddy")
    } detail: {
      Group {
        switch destination {
        case .today:
          todayView
        case .recipes:
          #if os(iOS)
          recipesNavigation
          #else
          recipeLibrary
          #endif
        case .cookbooks:
          CookbooksView(recipes: recipes)
        case .mealPlans:
          MealPlansView(recipes: recipes, searchText: searchText, openPlanID: openPlanID, openGroceries: shouldOpenGroceries,
                        onStartCooking: { startCooking($0) })
        case .favorites:
          recipeLibrary
        case .sharedWithMe:
          SharedWithMeView(recipes: recipes, cookbooks: cookbooks)
        case .search:
          recipeSearchContent(query: searchText)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(palette.paper)
      .searchable(text: $searchText, prompt: destination == .mealPlans ? "Find a meal plan" : "Find a recipe")
    }
    .navigationSplitViewStyle(.balanced)
    #if os(macOS)
    .toolbar {
      ToolbarItem(placement: .automatic) {
        Button(action: checkCloudStatus) {
          Label("Settings", systemImage: "gearshape")
            .labelStyle(.iconOnly)
        }
        .help("Open Apron Buddy settings")
        .accessibilityValue(cloudSyncStatus)
      }
    }
    #endif
  }

  private func handleOpenURL(_ url: URL) {
    guard !CloudKitShareArrival.isInvitation(url) else { return }
    guard url.scheme == "apronbuddy" else {
      pendingImport = SharedImportPayload(sourceURL: url.absoluteString, title: url.host ?? "Shared link")
      isImportPresented = true
      return
    }
    let identifier = url.pathComponents.dropFirst().first
    switch url.host {
    #if os(iOS)
    case "cooking":
      if let id = identifier.flatMap(UUID.init(uuidString:)), activeCookingSessions.contains(where: { $0.id == id }) {
        cooking.requestPresentation(for: id)
      }
    #endif
    case "recipe":
      guard let identifier, let id = UUID(uuidString: identifier),
            let recipe = recipes.first(where: { $0.id == id }) else { return }
      selectedRecipe = recipe
    case "cookbook":
      guard let identifier, let id = UUID(uuidString: identifier) else { return }
      selectDestination(.cookbooks)
      selectedCookbook = cookbooks.first { $0.id == id }
    case "mealplan", "groceries":
      guard let identifier, let id = UUID(uuidString: identifier) else { return }
      selectDestination(.mealPlans)
      openPlanID = id
      shouldOpenGroceries = url.host == "groceries"
    case "mealplans":
      selectDestination(.mealPlans)
    case "shared":
      selectDestination(.sharedWithMe)
    default:
      pendingImport = SharedImportPayload(sourceURL: url.absoluteString, title: url.host ?? "Shared link")
      isImportPresented = true
    }
  }

  private var todayView: some View {
    let featured = RecipeRotation.ranked(recipes, on: .now).first
    return ScrollView {
      VStack(alignment: .leading, spacing: 30) {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 5) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
              .font(.caption.weight(.semibold))
              .tracking(1.3)
              .foregroundStyle(palette.accent)
            Text("A little inspiration")
              .font(.largeTitle.weight(.semibold))
              .foregroundStyle(palette.ink)
          }
          Spacer(minLength: 8)
          Button {
            isImportPresented = true
          } label: {
            Label("Import", systemImage: "plus")
              .font(.subheadline.weight(.semibold))
              .padding(.horizontal, 16)
              .padding(.vertical, 11)
              .background(palette.strongAccent, in: Capsule())
              .foregroundStyle(.white)
          }
          .buttonStyle(.plain)
        }

        TodayMealPlans(plans: mealPlans, recipes: recipes, startCooking: startCooking)

        if let featured {
          Button {
            selectedRecipe = featured
          } label: {
            FeaturedRecipeCard(recipe: featured)
              .accessibilityHidden(true)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Tonight’s pick, \(featured.name), \(featured.prepMinutes + featured.cookMinutes) minutes, \(featured.category)")
          .accessibilityHint("Opens the recipe details.")
          .contextMenu {
            Button("Edit last cooked…", systemImage: "calendar") { editsFeaturedCookingDate = featured }
          }
        }

        VStack(alignment: .leading, spacing: 15) {
          HStack(alignment: .firstTextBaseline) {
            Text("Made for your table")
              .font(.title2.weight(.semibold))
              .foregroundStyle(palette.ink)
            Spacer()
            Button("See all") { selectDestination(.recipes) }
              .font(.subheadline.weight(.medium))
              .foregroundStyle(palette.accent)
          }

          LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 16)], alignment: .leading, spacing: 16) {
            ForEach(Array(recipes.lazy.filter { $0.id != featured?.id }.prefix(4))) { recipe in
              RecipeTile(recipe: recipe, cookbooks: cookbooks, allRecipes: recipes) {
                selectedRecipe = recipe
              }
            }
          }
        }

        HStack(spacing: 14) {
          Image(systemName: "sparkles")
            .font(.title3)
            .foregroundStyle(palette.accent)
            .frame(width: 44, height: 44)
            .background(palette.softAccent, in: Circle())
          VStack(alignment: .leading, spacing: 3) {
            Text("Found a recipe you love?")
              .font(.subheadline.weight(.semibold))
            Text("Share a link, PDF, or document and Apron Buddy will tidy it up.")
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
          Spacer(minLength: 0)
          Button { isImportPresented = true } label: {
            Image(systemName: "arrow.right")
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(palette.accent)
          }
          .accessibilityLabel("Import a recipe")
        }
        .padding(16)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
      }
      .padding(.horizontal, 26)
      .padding(.top, 26)
      .padding(.bottom, 36)
      .frame(maxWidth: 1040, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .topLeading)
    }
    .background(palette.paper)
    .navigationTitle("Today")
  }

  private var pantryOptions: [String] {
    let names = recipes.lazy.flatMap(\.ingredients).map(IngredientNormalization.groceryName)
    var byKey: [String: String] = [:]
    for name in names where !name.isEmpty {
      let key = IngredientNormalization.key(name)
      if byKey[key] == nil { byKey[key] = name }
    }
    return byKey.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }

  private var recipeLibrary: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        HStack(alignment: .firstTextBaseline) {
          VStack(alignment: .leading, spacing: 5) {
            Text(destination == .favorites ? "Saved for later" : "Your collection")
              .font(.largeTitle.weight(.semibold))
              .foregroundStyle(palette.ink)
            Text("\(visibleRecipes.count) recipes, ready when you are")
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
          Spacer()
          Button { isImportPresented = true } label: {
            Label("Add recipe", systemImage: "plus")
              .font(.subheadline.weight(.semibold))
          }
          .buttonStyle(.borderedProminent)
          .tint(palette.strongAccent)
        }

        if destination == .recipes {
          Button(pantryIngredients.isEmpty ? "Cook with what I have" : "Pantry filter · \(pantryIngredients.count) selected", systemImage: "basket") {
            showsPantry = true
          }
          .buttonStyle(.bordered)
          .tint(palette.accent)
          .disabled(pantryOptions.isEmpty)

          #if os(iOS)
          NavigationLink(value: AppDestination.sharedWithMe) {
            HStack(spacing: 10) {
              Label("Shared with me", systemImage: AppDestination.sharedWithMe.symbol)
                .font(.subheadline.weight(.semibold))
              Spacer()
              Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .accessibilityHidden(true)
            }
            .foregroundStyle(palette.accent)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 12))
          }
          .buttonStyle(.plain)
          #endif

          HStack {
            Button {
              favoritesOnly.toggle()
            } label: {
              Label(favoritesOnly ? "Favorites" : "All recipes", systemImage: favoritesOnly ? "heart.fill" : "heart")
                .font(.caption.weight(.semibold))
                .foregroundStyle(favoritesOnly ? Color.white : palette.accent)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(favoritesOnly ? palette.strongAccent : palette.softAccent.opacity(0.55), in: Capsule())
            }
            .buttonStyle(.plain)
            RecipeFilterMenu(
              categories: recipeCategories,
              category: $selectedCategory,
              goodFor: $selectedGoodFor,
              minimumRating: $minimumRating
            )
            Spacer()
            Text("\(visibleRecipes.count) shown")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }

        if visibleRecipes.isEmpty {
          if recipes.isEmpty {
            ContentUnavailableView("No recipes yet", systemImage: "book.closed", description: Text("Import a recipe from a link or document to start your collection."))
              .frame(maxWidth: .infinity, minHeight: 320)
          } else {
            ContentUnavailableView("No matching recipes", systemImage: "line.3.horizontal.decrease.circle", description: Text("Try another search or clear one of the filters."))
              .frame(maxWidth: .infinity, minHeight: 320)
          }
        } else {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 18)], alignment: .leading, spacing: 18) {
            ForEach(visibleRecipes) { recipe in
              RecipeTile(recipe: recipe, cookbooks: cookbooks, allRecipes: recipes) {
                selectedRecipe = recipe
              }
            }
          }
        }
      }
      .padding(26)
      .frame(maxWidth: 1040, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .topLeading)
    }
    .background(palette.paper)
    .navigationTitle(destination.title)
  }

  private func receiveSharedImports() {
    guard pendingImport == nil, let next = SharedImportQueue.takeNextPending() else { return }
    pendingImport = next
    isImportPresented = true
  }

  @MainActor
  private func refreshCloudSync() async {
    cloudSyncStatus = await CloudKitCookbookStore.shared.accountStatusMessage()
    guard cloudSyncStatus == "iCloud sync is on", householdLibrary?.isActive != true else { return }

    do {
      for cookbook in cookbooks where cookbook.isCloudShared {
        try await SharedCookbookImporter.refresh(cookbook, recipes: recipes, in: modelContext)
      }
      try? modelContext.save()
    } catch {
      cloudSyncStatus = "iCloud sync needs attention"
    }
  }
}

private struct FeaturedRecipeCard: View {
  @KitchenPalette private var palette
  var recipe: Recipe

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      RecipeArtwork(recipe: recipe, height: 235)
      VStack(alignment: .leading, spacing: 9) {
        Text("TONIGHT’S PICK")
          .font(.caption.weight(.bold))
          .tracking(1.2)
          .foregroundStyle(palette.accent)
        Text(recipe.name)
          .font(.system(.largeTitle, design: .serif, weight: .semibold))
          .foregroundStyle(palette.ink)
          .fixedSize(horizontal: false, vertical: true)
        Label("\(recipe.category) · \(recipe.prepMinutes + recipe.cookMinutes) min", systemImage: "clock")
          .font(.subheadline.weight(.medium))
          .foregroundStyle(palette.ink)
      }
      .padding(24)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .background(palette.surface)
    .clipShape(RoundedRectangle(cornerRadius: 24))
    .overlay(alignment: .topTrailing) {
      Image(systemName: "arrow.up.right")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(palette.ink)
        .frame(width: 44, height: 44)
        .background(.regularMaterial, in: Circle())
        .padding(17)
    }
  }
}

private struct RecipeTile: View {
  @KitchenPalette private var palette
  @Environment(\.modelContext) private var modelContext
  @State private var editsLastCooked = false
  var recipe: Recipe
  var cookbooks: [Cookbook]
  var allRecipes: [Recipe]
  var onOpen: () -> Void

  var body: some View {
    ZStack(alignment: .topTrailing) {
      Button(action: onOpen) {
        VStack(alignment: .leading, spacing: 10) {
          RecipeArtwork(recipe: recipe, height: 160)
            .clipShape(RoundedRectangle(cornerRadius: 16))
          VStack(alignment: .leading, spacing: 4) {
            Text(recipe.name)
              .font(.headline.weight(.semibold))
              .foregroundStyle(palette.ink)
              .lineLimit(2)
            Text("\(recipe.category) · \(recipe.prepMinutes + recipe.cookMinutes) min")
              .font(.subheadline)
              .foregroundStyle(palette.ink)
            if recipe.rating > 0 {
              Label("\(recipe.rating) out of 5 stars", systemImage: "star.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.accent)
            }
            if let lastCooked = recipe.lastCooked {
              Text("Last cooked \(lastCooked.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption)
                .foregroundStyle(palette.ink)
            }
          }
          .padding(.horizontal, 12)
          .padding(.bottom, 12)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityHidden(true)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(recipe.name), \(recipe.category), \(recipe.prepMinutes + recipe.cookMinutes) minutes\(recipe.isFavorite ? ", favorite" : "")")
      .accessibilityValue(recipe.lastCooked.map { "Last cooked \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "")
      .accessibilityHint("Opens the recipe ingredients and cooking instructions.")

      HStack(spacing: 8) {
        if recipe.isFavorite {
          Image(systemName: "heart.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(palette.warning)
            .frame(width: 44, height: 44)
            .background(.regularMaterial, in: Circle())
            .accessibilityHidden(true)
        }
        Menu {
          Button("Edit last cooked…", systemImage: "calendar") { editsLastCooked = true }
          if cookbooks.isEmpty {
            Button("Create a cookbook first", systemImage: "books.vertical") { }
              .disabled(true)
          } else {
            Section("Add to cookbook") {
              ForEach(cookbooks) { cookbook in
                let isIncluded = recipe.cookbookIDs.contains(cookbook.id)
                Button {
                  recipe.add(to: cookbook.id)
                  saveAndSync(cookbook)
                } label: {
                  Label(cookbook.name, systemImage: isIncluded ? "checkmark" : "books.vertical")
                }
                .disabled(isIncluded)
              }
            }
            Section("Copy to cookbook") {
              ForEach(cookbooks) { cookbook in
                Button(cookbook.name, systemImage: "document.on.document") {
                  duplicate(recipe, into: cookbook)
                }
              }
            }
          }
        } label: {
          Image(systemName: "ellipsis")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.accent)
            .frame(width: 44, height: 44)
            .background(.regularMaterial, in: Circle())
            .contentShape(Circle())
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        #endif
        .buttonStyle(.plain)
        .accessibilityLabel("Options for \(recipe.name)")
      }
      .padding(9)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
    .sheet(isPresented: $editsLastCooked) {
      RecipeCookingDateEditor(recipe: recipe)
    }
  }

  private func duplicate(_ source: Recipe, into cookbook: Cookbook) {
    let copy = Recipe(
      name: "\(source.name) (Copy)",
      summary: source.summary,
      userNotes: source.userNotes,
      category: source.category,
      servings: source.servings,
      caloriesPerServing: source.caloriesPerServing,
      prepMinutes: source.prepMinutes,
      cookMinutes: source.cookMinutes,
      difficulty: source.difficulty,
      ingredients: source.ingredients,
      steps: source.steps,
      sourceURL: source.sourceURL,
      sourceName: source.sourceName,
      isFavorite: source.isFavorite,
      photoData: source.photoData,
      cookbookIDs: [cookbook.id],
      goodFor: source.goodFor,
      rating: source.rating
    )
    modelContext.insert(copy)
    saveAndSync(cookbook)
  }

  private func saveAndSync(_ cookbook: Cookbook) {
    try? modelContext.save()
    guard cookbook.isCloudShared else { return }
    let currentRecipes = (try? modelContext.fetch(FetchDescriptor<Recipe>())) ?? allRecipes
    Task { @MainActor in
      try? await SharedCookbookImporter.refresh(cookbook, recipes: currentRecipes, in: modelContext)
    }
  }
}

/// Artwork displayed for a recipe.
struct RecipeArtwork: View {
  var recipe: Recipe
  var height: CGFloat
  var accessibilityDescription: String? = nil

  private var storedImage: Image? {
    guard let data = recipe.photoData else { return nil }
    #if canImport(UIKit)
    if let image = UIImage(data: data) { return Image(uiImage: image) }
    #elseif canImport(AppKit)
    if let image = NSImage(data: data) { return Image(nsImage: image) }
    #endif
    return nil
  }

  var body: some View {
    GeometryReader { geometry in
      Group {
        if let storedImage {
          storedImage
            .resizable()
            .scaledToFill()
        } else {
          ZStack {
            LinearGradient(colors: gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
              .fill(.white.opacity(0.2))
              .frame(width: height * 0.9, height: height * 0.9)
              .offset(x: height * 0.34, y: -height * 0.2)
            Circle()
              .stroke(.white.opacity(0.26), lineWidth: 1)
              .frame(width: height * 0.72, height: height * 0.72)
              .offset(x: -height * 0.36, y: height * 0.3)
            DishCategoryArtwork(category: dishCategory)
              .frame(width: height * 0.56, height: height * 0.56)
          }
          .clipped()
        }
      }
      .frame(width: geometry.size.width, height: geometry.size.height)
      .clipped()
    }
    .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
    .frame(height: height)
    .clipped()
    .accessibilityLabel(accessibilityDescription ?? "")
    .accessibilityHidden(accessibilityDescription == nil)
  }

  private var dishCategory: DishCategory {
    DishCategory.infer(name: recipe.name, category: recipe.category, ingredients: recipe.ingredients)
  }

  private var gradientColors: [Color] { dishCategory.colors }
}

extension Color {
  static var misePaper: Color { adaptive(light: (0.96, 0.95, 0.91), dark: (0.12, 0.14, 0.12)) }
  static var miseSurface: Color { adaptive(light: (0.99, 0.98, 0.95), dark: (0.18, 0.20, 0.17)) }
  static var miseInk: Color { adaptive(light: (0.16, 0.18, 0.14), dark: (0.92, 0.93, 0.88)) }
  static var miseOlive: Color { adaptive(light: (0.29, 0.38, 0.25), dark: (0.64, 0.74, 0.51)) }
  static var miseSage: Color { adaptive(light: (0.87, 0.90, 0.81), dark: (0.27, 0.32, 0.24)) }
  static var miseCoral: Color { adaptive(light: (0.75, 0.29, 0.21), dark: (0.95, 0.50, 0.38)) }

  private static func adaptive(
    light: (CGFloat, CGFloat, CGFloat),
    dark: (CGFloat, CGFloat, CGFloat)
  ) -> Color {
    #if canImport(UIKit)
    Color(uiColor: UIColor { traits in
      let values = traits.userInterfaceStyle == .dark ? dark : light
      return UIColor(red: values.0, green: values.1, blue: values.2, alpha: 1)
    })
    #elseif canImport(AppKit)
    Color(nsColor: NSColor(name: nil) { appearance in
      let values = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
      return NSColor(red: values.0, green: values.1, blue: values.2, alpha: 1)
    })
    #else
    Color(red: light.0, green: light.1, blue: light.2)
    #endif
  }
}
