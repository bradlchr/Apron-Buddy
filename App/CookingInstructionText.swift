import SwiftUI

/// Renders cooking instructions with recognized time mentions.
struct CookingInstructionText: View {
  @KitchenPalette private var palette
  var instruction: String
  var font: Font = .title3
  var emphasizesText = false
  var startTimer: (Int) -> Void

  var body: some View {
    Text(linkedInstruction)
      .font(font)
      .foregroundStyle(emphasizesText ? AnyShapeStyle(palette.ink) : AnyShapeStyle(.secondary))
      .environment(\.openURL, OpenURLAction { url in
        guard url.scheme == "apronbuddy-timer", let seconds = Int(url.lastPathComponent) else { return .discarded }
        startTimer(seconds)
        return .handled
      })
      .tint(palette.accent)
  }

  private var linkedInstruction: AttributedString {
    var result = AttributedString(instruction)
    for mention in CookingTimeMention.matches(in: instruction).reversed() {
      guard let lower = AttributedString.Index(mention.range.lowerBound, within: result),
            let upper = AttributedString.Index(mention.range.upperBound, within: result) else { continue }
      result[lower..<upper].link = URL(string: "apronbuddy-timer://start/\(mention.seconds)")
      result[lower..<upper].underlineStyle = .single
    }
    return result
  }
}
