#if os(iOS)
import SwiftUI
import UIKit

/// The sheet presenting an active cooking session.
struct CookingSheet: View {
  @KitchenPalette private var palette
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .largeTitle) private var kitchenTitleSize = 54.0
  @ScaledMetric(relativeTo: .title) private var kitchenInstructionSize = 34.0
  @State private var confirmsEnding = false
  @State private var showsIngredients = false
  @State private var showsCompletionError = false

  var cooking: CookingSessionStore
  var sessionID: UUID? = nil
  var fallbackIngredients: [String] = []
  var minimizeFloatingWindow: (() -> Void)? = nil
  var usesKitchenLayout = false
  var recordCompletion: ([UUID]) throws -> Void

  private var isFloating: Bool { minimizeFloatingWindow != nil }
  private var contentWidth: CGFloat { usesKitchenLayout ? 970 : 650 }
  private var pinsStepSummary: Bool { usesKitchenLayout && !dynamicTypeSize.isAccessibilitySize }

  var body: some View {
    let displayed = sessionID == nil ? cooking.session : sessionID.flatMap { cooking.session(withID: $0) }
    if let session = displayed {
      ScrollView {
        VStack(alignment: .leading, spacing: isFloating ? 12 : 22) {
          if !usesKitchenLayout {
            if !isFloating { header(for: session) }
            stepProgress(for: session)
          }
          if !pinsStepSummary { stepHeading(for: session) }

          CookingInstructionText(
            instruction: session.currentInstructions,
            font: usesKitchenLayout ? .system(size: kitchenInstructionSize) : isFloating ? .body : .title3,
            emphasizesText: usesKitchenLayout || isFloating
          ) { seconds in
            Task { await cooking.startTimer(seconds: seconds, sessionID: session.id) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)

          if session.step.defaultTimerSeconds > 0 || session.timers[session.stepIndex] != nil || cooking.timerMessage != nil {
            stepTimer(for: session)
          }

          if let message = cooking.activityMessage {
            Text(message)
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
        .padding(isFloating ? 16 : 24)
        .frame(maxWidth: contentWidth)
        .frame(maxWidth: .infinity)
      }
      .id(session.stepIndex)
      .defaultScrollAnchor(pinsStepSummary ? .center : .top, for: .alignment)
      .frame(maxHeight: .infinity)
      .background(isFloating ? Color.clear : palette.paper)
      .safeAreaInset(edge: .top, spacing: 0) {
        if usesKitchenLayout {
          VStack(spacing: 0) {
            header(for: session)
              .padding(.horizontal, 24)
              .padding(.vertical, 12)
              .frame(maxWidth: contentWidth)
              .frame(maxWidth: .infinity)
              .background(palette.surface)

            VStack(alignment: .leading, spacing: 12) {
              stepProgress(for: session)
              if pinsStepSummary { stepHeading(for: session) }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: contentWidth)
            .frame(maxWidth: .infinity)
            .background(palette.paper)
          }
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        stepControls(for: session)
          .padding(.horizontal, isFloating ? 12 : 24)
          .padding(.vertical, isFloating ? 8 : 12)
          .frame(maxWidth: contentWidth)
          .frame(maxWidth: .infinity)
          .background(isFloating ? Color.clear : palette.surface)
      }
      .confirmationDialog("End this cooking session?", isPresented: $confirmsEnding, titleVisibility: .visible) {
        Button("End cooking", role: .destructive) { finish(session) }
      }
      .alert("Couldn’t save the last cooked date", isPresented: $showsCompletionError) {
        Button("OK", role: .cancel) { }
      }
    }
  }

  @ViewBuilder
  private func stepProgress(for session: CookingSession) -> some View {
    ProgressView(value: Double(session.stepIndex + 1), total: Double(session.steps.count))
      .tint(palette.accent)
      .accessibilityHidden(true)

    Text("Step \(session.stepIndex + 1) of \(session.steps.count) · Serves \(session.servings)")
      .font((usesKitchenLayout ? Font.title2 : .subheadline).weight(.semibold))
      .foregroundStyle(.secondary)
  }

  @ViewBuilder
  private func stepHeading(for session: CookingSession) -> some View {
    if let schedule = session.step.schedule {
      CookingScheduleHeader(schedule: schedule, session: session, currentStep: session.stepIndex, usesCompactLayout: isFloating)
    }

    Text(session.stepTitle)
      .font(usesKitchenLayout
        ? .system(size: kitchenTitleSize, weight: .semibold, design: .serif)
        : .system(isFloating ? .title2 : .largeTitle, design: .serif, weight: .semibold))
      .foregroundStyle(palette.ink)
      .accessibilityAddTraits(.isHeader)
  }

  private func header(for session: CookingSession) -> some View {
    HStack(alignment: .center) {
      Text(session.recipeName)
        .font((usesKitchenLayout ? Font.title2 : .headline).weight(.semibold))
        .foregroundStyle(palette.ink)
        .accessibilityAddTraits(.isHeader)
      Spacer()
      Button("Ingredients", systemImage: "list.bullet") { showsIngredients = true }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .frame(minWidth: 44, minHeight: 44)
        .popover(isPresented: $showsIngredients) {
          CookingIngredientsPeek(ingredients: session.ingredientMeasurements ?? fallbackIngredients)
            .presentationCompactAdaptation(.popover)
        }
      Button("Minimize cooking", systemImage: "chevron.down") { dismiss() }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .frame(minWidth: 44, minHeight: 44)
      Menu("Cooking options", systemImage: "ellipsis") {
        Button("End cooking", role: .destructive) { confirmsEnding = true }
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.glass)
      .frame(minWidth: 44, minHeight: 44)
    }
  }

  private func stepTimer(for session: CookingSession) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 16) {
          timerStatus(for: session)
          Spacer(minLength: 0)
          timerControl(for: session)
        }
        VStack(alignment: .leading, spacing: 12) {
          timerStatus(for: session)
          timerControl(for: session)
        }
      }
      if let message = cooking.timerMessage {
        Text(message)
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      if cooking.needsTimerPermission, let settingsURL = URL(string: UIApplication.openSettingsURLString) {
        Link("Open Settings", destination: settingsURL)
          .font(.subheadline.weight(.semibold))
      }
    }
    .padding(isFloating ? 12 : 16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
  }

  private func timerStatus(for session: CookingSession) -> some View {
    Label {
      VStack(alignment: .leading, spacing: 3) {
        Text("Step timer")
          .font((usesKitchenLayout ? Font.title2 : .subheadline).weight(.semibold))
        if let timer = session.timers[session.stepIndex] {
          TimelineView(.periodic(from: .now, by: 1)) { context in
            if context.date < timer.endsAt {
              Text(timerInterval: timer.startedAt...timer.endsAt, countsDown: true, showsHours: true)
                .monospacedDigit()
            } else {
              Text("Timer finished")
            }
          }
          .font(usesKitchenLayout ? .title : .subheadline)
          .foregroundStyle(.secondary)
        } else {
          Text(Duration.seconds(session.step.defaultTimerSeconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
            .font(usesKitchenLayout ? .title : .subheadline)
            .foregroundStyle(.secondary)
        }
      }
    } icon: {
      Image(systemName: "timer")
        .font(.title2)
        .foregroundStyle(palette.accent)
    }
  }

  private func timerControl(for session: CookingSession) -> some View {
    Group {
      if session.timers[session.stepIndex] != nil {
        Button("Stop timer") { cooking.stopTimer(sessionID: session.id) }
      } else {
        Button("Start timer") {
          Task { await cooking.startTimer(sessionID: session.id) }
        }
        .disabled(cooking.isStartingTimer)
      }
    }
    .buttonStyle(.bordered)
    .font(usesKitchenLayout ? .title3 : .body)
    .tint(palette.accent)
    .controlSize(isFloating ? .regular : .large)
  }

  private func stepControls(for session: CookingSession) -> some View {
    let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
    let isLastStep = session.stepIndex + 1 == session.steps.count
    return layout {
      Button {
        move(by: -1, in: session)
      } label: {
        Label("Previous", systemImage: "arrow.left")
          .frame(maxWidth: .infinity, minHeight: usesKitchenLayout ? 62 : 36)
      }
      .buttonStyle(.bordered)
      .disabled(session.stepIndex == 0)

      Button {
        if isLastStep {
          do {
            try recordCompletion(session.completedRecipeIDs)
            finish(session)
          } catch {
            showsCompletionError = true
          }
        } else {
          move(by: 1, in: session)
        }
      } label: {
        Label(isLastStep ? "Finish" : "Next step", systemImage: isLastStep ? "checkmark" : "arrow.right")
          .frame(maxWidth: .infinity, minHeight: usesKitchenLayout ? 62 : 36)
      }
      .buttonStyle(.borderedProminent)
      .tint(palette.strongAccent)
    }
    .font(usesKitchenLayout ? .title2.weight(.semibold) : .body)
    .controlSize(isFloating ? .regular : .large)
    .tint(palette.accent)
  }

  private func move(by offset: Int, in session: CookingSession) {
    Task { await cooking.move(by: offset, sessionID: session.id, from: session.stepIndex) }
  }

  private func finish(_ session: CookingSession) {
    cooking.finish(session.id)
    if let minimizeFloatingWindow {
      minimizeFloatingWindow()
    } else if !cooking.sessions.contains(where: { $0.libraryID == session.libraryID }) {
      dismiss()
    }
  }
}
#endif
