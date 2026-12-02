import AppIntents
import SwiftUI

/// The introductory interface shown to new users.
struct KitchenOnboardingView: View {
  @KitchenPalette private var palette
  @AppStorage(SiriIntegrationPreference.key) private var siriIntegrationEnabled = true
  @State private var showsShortcutSetup = false

  var onFinish: () -> Void

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          if showsShortcutSetup {
            shortcutSetup
          } else {
            welcome
          }
        }
        .padding(26)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, alignment: .top)
      }
      .defaultScrollAnchor(.center, for: .alignment)
      .background(palette.paper)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        Button {
          if showsShortcutSetup {
            onFinish()
          } else {
            showsShortcutSetup = true
          }
        } label: {
          Text(showsShortcutSetup ? "Start using Apron Buddy" : "Continue")
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(palette.strongAccent)
        .padding(.horizontal, 26)
        .padding(.vertical, 12)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .background(palette.paper)
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Skip setup", action: onFinish)
        }
      }
    }
    .foregroundStyle(palette.ink)
    .tint(palette.accent)
    .onChange(of: siriIntegrationEnabled) { _, _ in
      ApronBuddyShortcuts.updateAppShortcutParameters()
    }
    #if os(macOS)
    .frame(minWidth: 440, minHeight: 520)
    #endif
  }

  private var welcome: some View {
    VStack(alignment: .leading, spacing: 24) {
      VStack(alignment: .leading, spacing: 12) {
        Image("IconForestPreview")
          .resizable()
          .scaledToFit()
          .frame(width: 68, height: 68)
          .clipShape(.rect(cornerRadius: 16))
          .accessibilityHidden(true)
        Text("Welcome to Apron Buddy")
          .font(.system(.largeTitle, design: .serif, weight: .semibold))
          .accessibilityAddTraits(.isHeader)
      }

      OnboardingFeatureRow(title: "Save your recipes", detail: "Import from a website, a PDF, or a cookbook page.", symbol: "book.closed")
      OnboardingFeatureRow(title: "Plan meals and groceries", detail: "Build a meal plan from your recipes and make a grocery list.", symbol: "calendar")
      OnboardingFeatureRow(title: "Cook one step at a time", detail: "See ingredient amounts in the instructions and start timers as you go.", symbol: "fork.knife")
    }
  }

  private var shortcutSetup: some View {
    VStack(alignment: .leading, spacing: 18) {
      Image(systemName: "waveform")
        .font(.system(.largeTitle, weight: .semibold))
        .foregroundStyle(palette.accent)
        .accessibilityHidden(true)
      #if os(iOS)
      Text("Cook hands-free")
        .font(.system(.largeTitle, design: .serif, weight: .semibold))
        .accessibilityAddTraits(.isHeader)
      Text("Use Siri to read cooking steps, look up an ingredient, or start a timer.")
        .foregroundStyle(.secondary)
      #else
      Text("Use your recipes in Shortcuts")
        .font(.system(.largeTitle, design: .serif, weight: .semibold))
        .accessibilityAddTraits(.isHeader)
      Text("Use Apron Buddy actions in the Shortcuts app to open or share recipes.")
        .foregroundStyle(.secondary)
      #endif

      VStack(alignment: .leading, spacing: 14) {
        Toggle("Enable Siri & Shortcuts", isOn: $siriIntegrationEnabled)
          .font(.headline)
        #if os(iOS)
        if siriIntegrationEnabled {
          SiriShortcutsSetupHelp()
        }
        #endif
      }
      .padding(16)
      .background(palette.surface, in: .rect(cornerRadius: 20))

      Text("You can change this later in Apron Buddy Settings.")
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
  }
}

private struct OnboardingFeatureRow: View {
  @KitchenPalette private var palette

  var title: LocalizedStringKey
  var detail: LocalizedStringKey
  var symbol: String

  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      Image(systemName: symbol)
        .font(.title3.weight(.semibold))
        .foregroundStyle(palette.accent)
        .frame(width: 44, height: 44)
        .background(palette.softAccent, in: .rect(cornerRadius: 13))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(.headline)
        Text(detail)
          .foregroundStyle(.secondary)
      }
    }
    .accessibilityElement(children: .combine)
  }
}
