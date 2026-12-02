import AppIntents
import SwiftUI

/// Displays the status of cloud synchronization.
struct CloudSyncStatusView: View {
  @KitchenPalette private var palette
  @Environment(\.dismiss) private var dismiss
  @AppStorage(SiriIntegrationPreference.key) private var siriIntegrationEnabled = true
  @State private var showsGettingStarted = false

  var status: String
  var onRefresh: () -> Void
  var showsDoneButton = true

  private var isAvailable: Bool {
    status == "iCloud sync is on"
  }

  private var hasNoAccount: Bool {
    status == "Sign in to iCloud to sync"
  }

  private var iCloudDescription: String {
    if isAvailable {
      return "Recipes and cookbooks sync through your private iCloud account. Shared cookbooks and recipes use Apple’s CloudKit sharing controls."
    }
    if hasNoAccount {
      return "Your recipes stay on this device. Sign in to iCloud in Settings to sync recipes and cookbooks across your devices."
    }
    return "Apron Buddy couldn’t confirm your iCloud connection. Check your connection and try again."
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          NavigationLink {
            AppearanceSettingsView()
          } label: {
            Label("Appearance", systemImage: "paintpalette")
          }
          NavigationLink {
            HouseholdLibrarySettings()
          } label: {
            Label("Household", systemImage: "house")
          }
          NavigationLink {
            TipJarView()
          } label: {
            Label("Chef’s Tip Jar", systemImage: "heart")
          }
          Button("Getting started", systemImage: "book.closed") { showsGettingStarted = true }
        }
        .listRowBackground(palette.surface)

        Section {
          Toggle("Enable Siri & Shortcuts", isOn: $siriIntegrationEnabled)
            .accessibilityHint("Allows Siri and Shortcuts to use Apron Buddy actions.")

          #if os(iOS)
          if siriIntegrationEnabled {
            SiriShortcutsSetupHelp()
          }
          #endif
        } header: {
          Text("Siri & Shortcuts")
        }
        .listRowBackground(palette.surface)

        Section("iCloud") {
          Label(status, systemImage: isAvailable ? "checkmark.icloud" : "icloud.slash")
            .font(.headline)
            .foregroundStyle(isAvailable ? palette.accent : Color.primary)

          Text(iCloudDescription)
            .foregroundStyle(.secondary)

          Button("Check iCloud again", systemImage: "arrow.clockwise", action: onRefresh)
        }
        .listRowBackground(palette.surface)

        Section("Try saying") {
          VStack(alignment: .leading, spacing: 4) {
            Text("Open a recipe")
              .font(.subheadline.weight(.semibold))
            Text("“Siri, open my chicken enchiladas in Apron Buddy.”")
              .foregroundStyle(.secondary)
          }
          .accessibilityElement(children: .combine)

          VStack(alignment: .leading, spacing: 4) {
            Text("Share a recipe")
              .font(.subheadline.weight(.semibold))
            Text("“Siri, share my chicken enchiladas in Apron Buddy.”\n“Siri, send a recipe to Mom with Apron Buddy.”")
              .foregroundStyle(.secondary)
          }
          .accessibilityElement(children: .combine)

          Text("Siri can match a partial or remembered name, then asks you to confirm the recipe and person. Apron Buddy opens a Messages or Mail draft with a private iCloud share link. Review the draft and tap Send to share it.")
            .foregroundStyle(.secondary)

          #if os(iOS)
          VStack(alignment: .leading, spacing: 4) {
            Text("While you’re cooking")
              .font(.subheadline.weight(.semibold))
            Text("“Siri, read the instructions in Apron Buddy.”\n“Siri, go to the next step in Apron Buddy.”\n“Siri, ask about an ingredient in Apron Buddy.”\n“Siri, start this step’s timer in Apron Buddy.”")
              .foregroundStyle(.secondary)
          }
          .accessibilityElement(children: .combine)
          #endif
        }
        .listRowBackground(palette.surface)
      }
      .foregroundStyle(palette.ink)
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      .background(palette.paper)
      .tint(palette.accent)
      #if os(macOS)
      .navigationTitle("Apron Buddy Settings")
      #else
      .navigationTitle("Settings")
      #endif
      .toolbar {
        if showsDoneButton {
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") { dismiss() }
          }
        }
      }
    }
    #if os(macOS)
    .frame(minWidth: 360, minHeight: 460)
    #endif
    .onChange(of: siriIntegrationEnabled) { _, _ in
      ApronBuddyShortcuts.updateAppShortcutParameters()
    }
    .sheet(isPresented: $showsGettingStarted) {
      KitchenOnboardingView { showsGettingStarted = false }
    }
  }
}

@MainActor
/// The root interface for app settings.
struct AppSettingsRootView: View {
  @State private var cloudStatus = "Checking iCloud…"

  var body: some View {
    CloudSyncStatusView(status: cloudStatus, onRefresh: refresh, showsDoneButton: false)
      .task { await updateCloudStatus() }
  }

  private func refresh() {
    Task { await updateCloudStatus() }
  }

  private func updateCloudStatus() async {
    cloudStatus = await CloudKitCookbookStore.shared.accountStatusMessage()
  }
}
