#if os(iOS)
import AppIntents
import SwiftUI
import UIKit

/// Explains how to use Siri shortcuts with the app.
struct SiriShortcutsSetupHelp: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        Text("“Siri, test shortcuts in Apron Buddy.”")
          .font(.subheadline.weight(.semibold))
        Text("Try this phrase and choose Allow if Siri asks for permission.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      .accessibilityElement(children: .combine)

      ShortcutsLink()
        .buttonStyle(.borderless)

      if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
        Link(destination: settingsURL) {
          Label("Open System Settings", systemImage: "gearshape")
        }
        .buttonStyle(.borderless)
        .font(.subheadline.weight(.medium))
      }
    }
  }
}
#endif
