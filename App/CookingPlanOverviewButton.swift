import SwiftUI

/// Presents the whole meal timeline without changing cooking progress.
struct CookingPlanOverviewButton: View {
  @KitchenPalette private var palette
  @State private var isShowingOverview = false

  var session: CookingSession
  var currentStep: Int

  var body: some View {
    Button {
      isShowingOverview = true
    } label: {
      Label("Plan overview", systemImage: "calendar")
        .frame(minHeight: 34)
    }
    .buttonStyle(.bordered)
    .tint(palette.accent)
    .sheet(isPresented: $isShowingOverview) {
      CookingPlanOverview(session: session, currentStep: currentStep)
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }
  }
}

private struct CookingPlanOverview: View {
  @KitchenPalette private var palette
  @Environment(\.dismiss) private var dismiss

  var session: CookingSession
  var currentStep: Int

  var body: some View {
    NavigationStack {
      List {
        Section(session.recipeName) {
          ForEach(session.steps.indices, id: \.self) { index in
            row(for: session.steps[index], index: index)
              .listRowBackground(index == currentStep ? palette.softAccent : palette.surface)
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(palette.paper)
      .navigationTitle("Plan overview")
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }

  private func row(for step: CookingSession.Step, index: Int) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(index == currentStep ? "Step \(index + 1) · Current step" : "Step \(index + 1)")
        .font(.caption.weight(.semibold))
        .foregroundStyle(index == currentStep ? palette.accent : .secondary)
      Text(step.title)
        .font(.headline)
        .foregroundStyle(palette.ink)
      if let schedule = step.schedule {
        CookingScheduleLabel(schedule: schedule)
      }
      let instructions = session.measurementVersion == CookingSession.measurementFormatVersion
        ? step.measuredInstructions ?? step.instructions : step.instructions
      if !instructions.isEmpty {
        Text(instructions)
          .font(.subheadline)
          .foregroundStyle(palette.ink)
      }
    }
    .padding(.vertical, 5)
    .accessibilityElement(children: .combine)
  }
}
