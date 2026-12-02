#if os(iOS)
import SwiftUI

/// An accessory for returning to the active cooking session.
struct CookingAccessory: View {
  @KitchenPalette private var palette
  @Environment(\.tabViewBottomAccessoryPlacement) private var placement
  var session: CookingSession
  var drawsGlass = true
  var usesCompactLabel = false
  var open: () -> Void

  private var isInline: Bool { placement == .inline }

  var body: some View {
    Button(action: open) {
      HStack(spacing: isInline ? 8 : 10) {
        if !usesCompactLabel {
          Image(systemName: "fork.knife")
            .font(.subheadline.weight(.semibold))
            .frame(width: isInline ? 28 : 34, height: isInline ? 28 : 34)
            .accessibilityHidden(true)
        }

        VStack(alignment: .leading, spacing: 1) {
          Text(session.recipeName)
            .font((usesCompactLabel ? Font.caption : .subheadline).weight(.semibold))
            .lineLimit(1)
          HStack(spacing: 6) {
            Text(isInline || usesCompactLabel ? "Step \(session.stepIndex + 1)" : "Step \(session.stepIndex + 1) · \(session.stepTitle)")
              .font(.caption)
              .lineLimit(1)
              .accessibilityLabel("Step \(session.stepIndex + 1), \(session.stepTitle)")
            if usesCompactLabel { countdown }
          }
        }
        Spacer(minLength: 4)
        if !usesCompactLabel { countdown }
        if !isInline && !usesCompactLabel {
          Image(systemName: "chevron.up")
            .font(.caption.weight(.semibold))
            .accessibilityHidden(true)
        }
      }
      .foregroundStyle(.white)
      .padding(.horizontal, isInline ? 10 : 12)
      .frame(maxWidth: .infinity, minHeight: 44, maxHeight: drawsGlass && placement == nil ? nil : .infinity)
      .glassEffect(drawsGlass ? .regular.tint(session.glassTint(primary: palette.cookingGlassTint)).interactive() : .identity, in: Capsule())
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityHint("Resumes cooking at the current step")
  }

  @ViewBuilder
  private var countdown: some View {
    if let end = session.nextTimerEnd {
      TimelineView(.explicit([.now, end])) { timeline in
        if timeline.date < end {
          Text(timerInterval: timeline.date...end, countsDown: true, showsHours: true)
            .font(.caption.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .fixedSize()
        }
      }
    }
  }
}

extension CookingSession {
  func glassTint(primary: Color) -> Color {
    let alternatives = [
      Color(red: 0.64, green: 0.23, blue: 0.13),
      Color(red: 0.19, green: 0.33, blue: 0.64),
      Color(red: 0.50, green: 0.24, blue: 0.52),
      Color(red: 0.48, green: 0.34, blue: 0.10),
      Color(red: 0.12, green: 0.42, blue: 0.45)
    ]
    guard let accentIndex, accentIndex > 0 else { return primary }
    return alternatives[(accentIndex - 1) % alternatives.count].opacity(0.85)
  }
}
#endif
