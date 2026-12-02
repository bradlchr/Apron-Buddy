#if os(iOS)
import SwiftUI
import UIKit

/// Reads device information from the cooking window.
struct CookingWindowDeviceReader: UIViewRepresentable {
  @Binding var isPad: Bool

  func makeUIView(context: Context) -> DeviceView {
    let view = DeviceView()
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: DeviceView, context: Context) {
    view.readDevice = { value in
      if isPad != value { isPad = value }
    }
  }

  final class DeviceView: UIView {
    var readDevice: ((Bool) -> Void)?

    override func didMoveToWindow() {
      super.didMoveToWindow()
      guard let window else { return }
      let isPad = window.traitCollection.userInterfaceIdiom == .pad
      Task { @MainActor [weak self] in self?.readDevice?(isPad) }
    }
  }
}
#endif
