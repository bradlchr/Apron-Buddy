import CloudKit
import Foundation

#if os(iOS)
import UIKit

@MainActor
final class CloudKitShareAppDelegate: NSObject, UIApplicationDelegate {
  func application(
    _ application: UIApplication,
    configurationForConnecting session: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    if let metadata = options.cloudKitShareMetadata { CloudKitShareArrival.receive(metadata) }
    let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
    if session.role == .windowApplication {
      configuration.delegateClass = CloudKitShareSceneDelegate.self
    }
    return configuration
  }

  func application(_ application: UIApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
    CloudKitShareArrival.receive(metadata)
  }
}

@MainActor
final class CloudKitShareSceneDelegate: UIResponder, UIWindowSceneDelegate {
  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    if let metadata = options.cloudKitShareMetadata { CloudKitShareArrival.receive(metadata) }
  }

  func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
    CloudKitShareArrival.receive(metadata)
  }
}
#elseif os(macOS)
import AppKit

@MainActor
final class CloudKitShareAppDelegate: NSObject, NSApplicationDelegate {
  func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
    CloudKitShareArrival.receive(metadata)
  }
}
#endif

@MainActor
enum CloudKitShareArrival {
  private static var pending: [CKShare.Metadata] = []
  private static var inProgress: CKRecord.ID?

  static func isInvitation(_ url: URL) -> Bool {
    let host = url.host()?.lowercased()
    return url.scheme == "https" && (host == "www.icloud.com" || host == "icloud.com")
      && url.pathComponents.dropFirst().first == "share"
  }

  static func receive(_ metadata: CKShare.Metadata) {
    let id = metadata.share.recordID
    guard inProgress != id, !pending.contains(where: { $0.share.recordID == id }) else { return }
    pending.append(metadata)
    NotificationCenter.default.post(name: .miseCloudKitShareAccepted, object: nil)
  }

  static func drain(_ accept: (CKShare.Metadata) async -> Void) async {
    guard inProgress == nil else { return }
    while !pending.isEmpty {
      let metadata = pending.removeFirst()
      inProgress = metadata.share.recordID
      await accept(metadata)
      inProgress = nil
    }
  }
}
