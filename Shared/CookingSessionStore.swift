#if os(iOS)
import ActivityKit
import AlarmKit
import Foundation
import Observation
import SwiftUI

/// Persists cooking sessions and coordinates each recipe’s activity and system timers.
@MainActor @Observable
final class CookingSessionStore {
  static let shared = CookingSessionStore()

  private struct Archive: Codable {
    var sessions: [CookingSession]
    var selectedID: UUID?
  }

  private(set) var sessions: [CookingSession] = []
  private(set) var selectedID: UUID?
  var session: CookingSession? { selectedID.flatMap(session(withID:)) }

  func session(withID id: UUID) -> CookingSession? {
    sessions.first { $0.id == id }
  }
  private(set) var presentationRequest = UUID()
  private(set) var activityMessage: String?
  private(set) var timerMessage: String?
  private(set) var needsTimerPermission = false
  private(set) var isStartingTimer = false

  @ObservationIgnored private var activityUpdate: Task<Void, Never>?
  @ObservationIgnored private var storedSessionData: Data?
  private static let storageKey = "activeCookingSession"

  private init() {
    reloadSessionFromStorage()
  }

  /// Reloads changed persisted data, rejecting sessions with an invalid step index.
  func reloadSessionFromStorage() {
    let data = UserDefaults.standard.data(forKey: Self.storageKey)
    guard data != storedSessionData else { return }
    storedSessionData = data
    if let data, let saved = try? JSONDecoder().decode(Archive.self, from: data) {
      sessions = saved.sessions.filter { $0.steps.indices.contains($0.stepIndex) }
      selectedID = saved.selectedID.flatMap { id in sessions.contains { $0.id == id } ? id : nil }
    } else if let data, var saved = try? JSONDecoder().decode(CookingSession.self, from: data),
              saved.steps.indices.contains(saved.stepIndex) {
      saved.accentIndex = 0
      sessions = [saved]
      selectedID = saved.id
    } else {
      sessions = []
      selectedID = nil
    }
  }

  /// Starts a nonempty session or reopens it for the same recipe or meal.
  func start(_ newSession: CookingSession) {
    guard newSession.steps.indices.contains(newSession.stepIndex) else { return }
    if let existing = sessions.first(where: { $0.hasSameSource(as: newSession) }) {
      requestPresentation(for: existing.id)
      return
    }
    let paletteIndices = Set(sessions.filter { $0.libraryID == newSession.libraryID }.compactMap(\.accentIndex))
    var session = newSession
    session.accentIndex = (0...paletteIndices.count).first { !paletteIndices.contains($0) }
    save(session)
    requestPresentation(for: session.id)
  }

  func select(_ id: UUID) {
    guard id != selectedID, session(withID: id) != nil else { return }
    selectedID = id
    timerMessage = nil
    needsTimerPermission = false
    activityMessage = nil
    persist()
    startActivityIfNeeded()
  }

  func focusLibrary(_ libraryID: String?) {
    guard session?.libraryID != libraryID || session == nil else { return }
    if let first = sessions.first(where: { $0.libraryID == libraryID }) {
      select(first.id)
    } else {
      selectedID = nil
      persist()
    }
  }

  /// Saves resolved instructions when the session ID and step count still match.
  func setStepMeasurements(_ instructions: [String], for id: UUID, resolved: Bool) {
    guard var session = session(withID: id), session.steps.count == instructions.count else { return }
    for index in session.steps.indices {
      session.steps[index].measuredInstructions = instructions[index]
    }
    session.resolvedStepMeasurements = resolved
    session.measurementVersion = CookingSession.measurementFormatVersion
    save(session)
  }

  /// Signals that the active session should be presented and starts its activity if possible.
  func requestPresentation(for id: UUID? = nil) {
    if let id {
      guard session(withID: id) != nil else { return }
      select(id)
    }
    guard session != nil else { return }
    presentationRequest = UUID()
    startActivityIfNeeded()
  }

  /// Removes one recipe without disturbing the other sessions or their timers.
  func finish(_ id: UUID) {
    guard let removed = session(withID: id) else { return }
    let activities = Activity<CookingActivityAttributes>.activities.filter { $0.attributes.sessionID == id }
    sessions.removeAll { $0.id == id }
    if selectedID == id {
      selectedID = sessions.first { $0.libraryID == removed.libraryID }?.id
      activityMessage = nil
      timerMessage = nil
      needsTimerPermission = false
    }
    persist()

    let previousUpdate = activityUpdate
    activityUpdate = Task {
      await previousUpdate?.value
      for activity in activities {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }
  }

  /// Moves one step when the session and starting index still match and the destination exists.
  func move(by offset: Int, sessionID: UUID, from index: Int) async {
    guard var session = session(withID: sessionID), session.stepIndex == index,
          offset == -1 || offset == 1,
          session.steps.indices.contains(index + offset) else { return }
    session.stepIndex += offset
    save(session)
    if selectedID == sessionID {
      timerMessage = nil
      needsTimerPermission = false
    }

    await updateActivity(for: session).value
  }

  @discardableResult
  private func updateActivity(for session: CookingSession) -> Task<Void, Never> {
    let content = activityContent(for: session)
    let activities = Activity<CookingActivityAttributes>.activities.filter { $0.attributes.sessionID == session.id }
    let previousUpdate = activityUpdate
    let update = Task {
      await previousUpdate?.value
      for activity in activities {
        await activity.update(content)
      }
    }
    activityUpdate = update
    return update
  }

  /// Requests a Live Activity for the active session when one is not already running.
  func startActivityIfNeeded() {
    guard let session else { return }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      activityMessage = String(localized: "Live Activities are turned off for Apron Buddy.")
      return
    }
    activityMessage = nil
    guard !Activity<CookingActivityAttributes>.activities.contains(where: { $0.attributes.sessionID == session.id }) else { return }

    do {
      let attributes = CookingActivityAttributes(
        sessionID: session.id,
        recipeName: String(session.recipeName.unicodeScalars.prefix(160)),
        stepCount: session.steps.count
      )
      _ = try Activity.request(attributes: attributes, content: activityContent(for: session), pushType: nil)
    } catch {
      activityMessage = String(localized: "Couldn’t start the cooking Live Activity. You can still follow the recipe here.")
    }
  }

  /// Reconciles session timers with AlarmKit's current and subsequent alarm updates.
  func observeTimers() async {
    let manager = AlarmManager.shared
    if let alarms = try? manager.alarms { reconcileTimers(alarms) }
    for await alarms in manager.alarmUpdates {
      reconcileTimers(alarms)
    }
  }

  /// Requests alarm authorization and starts a timer for the current step.
  /// - Parameter seconds: An override duration; nil uses the step's default.
  func startTimer(seconds: Int? = nil, sessionID: UUID? = nil) async {
    let target = sessionID ?? selectedID
    guard let target, let current = session(withID: target), current.timers[current.stepIndex] == nil, !isStartingTimer else { return }
    let duration = seconds.map(Double.init) ?? current.step.defaultTimerSeconds
    guard duration > 0 else { return }
    isStartingTimer = true
    timerMessage = nil
    needsTimerPermission = false
    defer { isStartingTimer = false }

    let manager = AlarmManager.shared
    do {
      let authorization = try await manager.requestAuthorization()
      guard authorization == .authorized else {
        needsTimerPermission = true
        timerMessage = String(localized: "Allow alarms for Apron Buddy in Settings to start a step timer.")
        return
      }
      guard session(withID: current.id)?.stepIndex == current.stepIndex else { return }

      let title = String(current.stepTitle.prefix(160))
      let alertTitle: LocalizedStringResource = "\(title)"
      let alert: AlarmPresentation.Alert
      if #available(iOS 26.1, *) {
        alert = .init(title: alertTitle)
      } else {
        alert = .init(title: alertTitle, stopButton: .init(text: "Stop", textColor: .white, systemImageName: "stop.fill"))
      }
      let attributes = AlarmAttributes(
        presentation: .init(alert: alert, countdown: .init(title: alertTitle)),
        metadata: CookingTimerMetadata(sessionID: current.id, title: title),
        tintColor: .green
      )
      let id = UUID()
      let startedAt = Date.now
      _ = try await manager.schedule(id: id, configuration: .timer(duration: duration, attributes: attributes))
      guard var latest = session(withID: current.id) else {
        try? Self.stopTimer(id: id)
        return
      }
      latest.timers[current.stepIndex] = .init(id: id, startedAt: startedAt, endsAt: startedAt.addingTimeInterval(duration))
      save(latest)
      startActivityIfNeeded()
      await updateActivity(for: latest).value
    } catch {
      timerMessage = String(localized: "Couldn’t start the system timer. Try again.")
    }
  }

  /// Stops the current step's timer and updates the session on success.
  func stopTimer(sessionID: UUID? = nil) {
    let target = sessionID ?? selectedID
    guard let target, var session = session(withID: target), let timer = session.timers[session.stepIndex] else { return }
    do {
      try Self.stopTimer(id: timer.id)
      session.timers.removeValue(forKey: session.stepIndex)
      save(session)
      updateActivity(for: session)
      timerMessage = nil
    } catch {
      timerMessage = String(localized: "Couldn’t stop the system timer. Try again.")
    }
  }

  /// Stops an alerting alarm or cancels a scheduled alarm; missing alarms are ignored.
  static func stopTimer(id: UUID) throws {
    let manager = AlarmManager.shared
    guard let alarm = try manager.alarms.first(where: { $0.id == id }) else { return }
    if alarm.state == .alerting {
      try manager.stop(id: id)
    } else {
      try manager.cancel(id: id)
    }
  }

  private func reconcileTimers(_ alarms: [Alarm]) {
    let ids = Set(alarms.map(\.id))
    for var session in sessions {
      let timers = session.timers.filter { ids.contains($0.value.id) }
      guard timers.count != session.timers.count else { continue }
      session.timers = timers
      save(session)
      updateActivity(for: session)
    }
  }

  private func activityContent(for session: CookingSession) -> ActivityContent<CookingActivityAttributes.ContentState> {
    .init(
      state: .init(
        stepIndex: session.stepIndex,
        stepTitle: String(session.stepTitle.unicodeScalars.prefix(160)),
        nextTimerEnd: session.nextTimerEnd
      ),
      staleDate: nil,
      relevanceScore: 100
    )
  }

  private func save(_ session: CookingSession) {
    if let index = sessions.firstIndex(where: { $0.id == session.id }) {
      sessions[index] = session
    } else {
      sessions.append(session)
    }
    persist()
  }

  private func persist() {
    let data = try? JSONEncoder().encode(Archive(sessions: sessions, selectedID: selectedID))
    storedSessionData = data
    UserDefaults.standard.set(data, forKey: Self.storageKey)
  }
}
#endif
