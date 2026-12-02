#if os(iOS)
import SwiftUI

/// A floating presentation of the current cooking session.
struct FloatingCookingWindow: View {
  @KitchenPalette private var palette
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.layoutDirection) private var layoutDirection
  @State private var expandedSessionID: UUID?
  @State private var dock = Dock()
  @GestureState private var dragTranslation = CGSize.zero

  var cooking: CookingSessionStore
  var sessions: [CookingSession]
  var bottomClearance: CGFloat
  var openFullCooking: () -> Void
  var recordCompletion: ([UUID]) throws -> Void

  var body: some View {
    let expandedSession = sessions.first { $0.id == expandedSessionID }
    let isExpanded = expandedSession != nil
    GeometryReader { geometry in
      let bounds = geometry.size
      let margin: CGFloat = 14
      let width = min(isExpanded ? 380 : 290, max(0, bounds.width - 2 * margin))
      let collapsedHeight = CGFloat(sessions.count) * 52 + CGFloat(max(0, sessions.count - 1)) * 8
      let height = min(isExpanded ? 410 : collapsedHeight, max(0, bounds.height - bottomClearance - 2 * margin))
      let left = margin + width / 2
      let right = max(left, bounds.width - left)
      let top = margin + height / 2
      let bottom = max(top, bounds.height - bottomClearance - top)
      let docksRight = dock.isTrailing == (layoutDirection == .leftToRight)
      let center = CGPoint(x: docksRight ? right : left, y: dock.isBottom ? bottom : top)
      let shape = RoundedRectangle(cornerRadius: 26)

      ZStack {
        if let session = expandedSession {
          VStack(spacing: 0) {
            FloatingCookingWindowHeader(
              recipeName: session.recipeName,
              minimize: { expandedSessionID = nil },
              openFull: {
                expandedSessionID = nil
                cooking.select(session.id)
                openFullCooking()
              }
            )
            .gesture(drag(from: center, in: bounds))
            .accessibilityAction(named: Text("Move to the other side")) { dock.isTrailing.toggle() }
            .accessibilityAction(named: Text("Move up or down")) { dock.isBottom.toggle() }

            Divider()
            CookingSheet(cooking: cooking, sessionID: session.id,
                         minimizeFloatingWindow: { expandedSessionID = nil }, recordCompletion: recordCompletion)
          }
          .background(palette.paper)
          .transition(.opacity)
        } else {
          ScrollView {
            GlassEffectContainer(spacing: 8) {
              VStack(spacing: 8) {
                ForEach(sessions) { session in
                  CookingAccessory(session: session) {
                    cooking.select(session.id)
                    expandedSessionID = session.id
                  }
                  .frame(height: 52)
                  .accessibilityHint("Opens the floating cooking window")
                }
              }
            }
          }
          .scrollDisabled(collapsedHeight <= height)
          .scrollIndicators(.hidden)
          .transition(.opacity)
        }
      }
      .frame(width: width, height: height)
      .clipShape(shape)
      .glassEffect(isExpanded ? .regular : .identity, in: shape)
      .position(
        x: min(right, max(left, center.x + dragTranslation.width)),
        y: min(bottom, max(top, center.y + dragTranslation.height))
      )
      .animation(reduceMotion ? nil : .smooth(duration: 0.34), value: expandedSessionID)
      .animation(reduceMotion ? nil : .snappy, value: dock)
    }
  }

  private func drag(from center: CGPoint, in bounds: CGSize) -> some Gesture {
    DragGesture(coordinateSpace: .global)
      .updating($dragTranslation) { value, translation, _ in
        translation = value.translation
      }
      .onEnded { value in
        let landsRight = center.x + value.translation.width > bounds.width / 2
        dock = Dock(
          isBottom: center.y + value.translation.height > (bounds.height - bottomClearance) / 2,
          isTrailing: landsRight == (layoutDirection == .leftToRight)
        )
      }
  }

  private struct Dock: Equatable {
    var isBottom = true
    var isTrailing = true
  }
}

private struct FloatingCookingWindowHeader: View {
  @KitchenPalette private var palette

  var recipeName: String
  var minimize: () -> Void
  var openFull: () -> Void

  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: "line.3.horizontal")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      Text(recipeName)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(palette.ink)
        .lineLimit(2)
        .accessibilityAddTraits(.isHeader)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button("Open full cooking view", systemImage: "arrow.up.left.and.arrow.down.right", action: openFull)
        .labelStyle(.iconOnly)
        .frame(width: 44, height: 44)
      Button("Minimize cooking", systemImage: "chevron.down", action: minimize)
        .labelStyle(.iconOnly)
        .frame(width: 44, height: 44)
    }
    .padding(.leading, 14)
    .padding(.trailing, 6)
    .buttonStyle(.plain)
    .foregroundStyle(palette.ink)
    .background(palette.surface)
    .contentShape(Rectangle())
  }
}
#endif
