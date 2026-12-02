import SwiftUI

/// Displays the timing and equipment for a step in a planned meal.
struct CookingScheduleLabel: View {
  @KitchenPalette private var palette
  var schedule: CookingSession.ScheduledStep

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Scheduled for \(schedule.start.formatted(date: .abbreviated, time: .shortened))")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(palette.accent)
      Text(schedule.estimated
        ? "\(schedule.station) · about \(schedule.duration) min"
        : "\(schedule.station) · \(schedule.duration) min")
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
  }
}

struct CookingScheduleHeader: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var schedule: CookingSession.ScheduledStep
  var session: CookingSession
  var currentStep: Int
  var usesCompactLayout = false

  var body: some View {
    let layout = dynamicTypeSize.isAccessibilitySize || usesCompactLayout
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    layout {
      CookingScheduleLabel(schedule: schedule)
        .frame(maxWidth: .infinity, alignment: .leading)
      CookingPlanOverviewButton(session: session, currentStep: currentStep)
    }
  }
}
