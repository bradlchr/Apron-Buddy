import Foundation

/// Equipment and the intended time to serve a meal.
struct MealKitchenSetup: Codable, Hashable, Sendable {
  var serveAt: Date
  var ovens = 1
  var burners = 4
}

struct MealCookingTimeline {
  enum Resource: Hashable {
    case cook
    case oven
    case burner
    case wait
  }

  struct Dish {
    var id: UUID
    var name: String
    var prepMinutes: Int
    var cookMinutes: Int
    var steps: [RecipeStep]

    init(_ recipe: Recipe) {
      id = recipe.id
      name = recipe.name
      prepMinutes = recipe.prepMinutes
      cookMinutes = recipe.cookMinutes
      steps = recipe.steps
    }
  }

  struct Entry: Identifiable {
    struct ID: Hashable {
      var dish: UUID
      var step: UUID
    }

    var id: ID { .init(dish: dishID, step: step.id) }
    var dishID: UUID
    var dish: String
    var step: RecipeStep
    var start: Date
    var duration: Int
    var resource: Resource
    var station: Int
    var estimated: Bool

    var stationName: String {
      switch resource {
      case .oven: String(localized: "Oven \(station)")
      case .burner: String(localized: "Burner \(station)")
      case .cook: String(localized: "Hands-on")
      case .wait: String(localized: "Wait")
      }
    }
  }

  var entries: [Entry] = []
  var needsOven = false
  var needsBurner = false

  private struct Instruction {
    var step: RecipeStep
    var resource: Resource
    var minutes: Int
    var estimated: Bool
  }

  private struct Reservation {
    var station: Int
    var start: Int
    var end: Int
  }

  static func make(dishes: [Dish], setup: MealKitchenSetup) -> Self {
    let instructions = dishes.map { (dish: $0, steps: prepare($0)) }
    let needsOven = setup.ovens < 1 && instructions.contains { $0.steps.contains { $0.resource == .oven } }
    let needsBurner = setup.burners < 1 && instructions.contains { $0.steps.contains { $0.resource == .burner } }
    guard !needsOven, !needsBurner else { return Self(needsOven: needsOven, needsBurner: needsBurner) }

    // Schedule the longest recipes first, working backward from serving time.
    let ordered = instructions.enumerated().sorted {
      let first = $0.element.steps.reduce(0) { $0 + $1.minutes }
      let second = $1.element.steps.reduce(0) { $0 + $1.minutes }
      return first == second ? $0.offset < $1.offset : first > second
    }
    var timeline = Self()
    var reservations: [Resource: [Reservation]] = [:]
    for item in ordered.map(\.element) {
      var deadline = 0
      for instruction in item.steps.reversed() {
        let capacity: Int = switch instruction.resource {
        case .oven: min(8, setup.ovens)
        case .burner: min(12, setup.burners)
        case .cook, .wait: 1
        }
        let available = reservations[instruction.resource, default: []]
        var reservation = latestSlot(station: 1, endingBy: deadline, duration: instruction.minutes, reservations: available)
        for station in 2..<(capacity + 1) {
          let candidate = latestSlot(station: station, endingBy: deadline, duration: instruction.minutes, reservations: available)
          if candidate.start > reservation.start { reservation = candidate }
        }
        if instruction.resource != .wait {
          reservations[instruction.resource, default: []].append(reservation)
        }
        timeline.entries.append(.init(
          dishID: item.dish.id, dish: item.dish.name, step: instruction.step,
          start: setup.serveAt.addingTimeInterval(Double(reservation.start) * 60),
          duration: instruction.minutes, resource: instruction.resource,
          station: reservation.station, estimated: instruction.estimated
        ))
        deadline = reservation.start
      }
    }
    timeline.entries.sort { $0.start < $1.start }
    return timeline
  }

  private static func latestSlot(station: Int, endingBy deadline: Int, duration: Int, reservations: [Reservation]) -> Reservation {
    var end = deadline
    for other in reservations.filter({ $0.station == station }).sorted(by: { $0.start > $1.start }) {
      if other.start < end && other.end > end - duration {
        end = other.start
      }
    }
    return Reservation(station: station, start: end - duration, end: end)
  }

  private static func prepare(_ dish: Dish) -> [Instruction] {
    let rows = dish.steps.map { step in
      let text = step.title + " " + step.detail
      let resource: Resource
      if text.range(of: #"(?i)\b(?:remove|take)\b[^.!?]*\b(?:oven|heat)\b[^.!?]*\b(?:rest|cool)\b"#, options: .regularExpression) != nil {
        resource = .wait
      } else if text.range(of: #"(?i)\b(oven|preheat|bake|roast|broil)\b"#, options: .regularExpression) != nil {
        resource = .oven
      } else if text.range(of: #"(?i)\b(simmer|boil|stovetop|sauté|saute|fry|skillet|medium heat|high heat|low heat)\b"#, options: .regularExpression) != nil {
        resource = .burner
      } else if text.range(of: #"(?i)\b(rest|chill|refrigerate|marinate|let .* rise|cool)\b"#, options: .regularExpression) != nil {
        resource = .wait
      } else {
        resource = .cook
      }
      let mentions = CookingTimeMention.matches(in: step.detail)
      let explicitSeconds = mentions.reduce(0) { min(86_400, $0 + $1.seconds) }
      let explicit = explicitSeconds > 0 ? (explicitSeconds + 59) / 60 : nil
      let duration = explicit ?? (step.timerMinutes > 0 ? min(step.timerMinutes, 1440) : nil)
      return (step: step, resource: resource, minutes: duration)
    }
    let kitchenSteps = rows.filter { $0.resource == .cook || $0.resource == .wait }
    let heatSteps = rows.filter { $0.resource == .oven || $0.resource == .burner }
    let prepEstimate = estimate(total: dish.prepMinutes, amounts: kitchenSteps.map(\.minutes), fallback: 5)
    let cookEstimate = estimate(total: dish.cookMinutes, amounts: heatSteps.map(\.minutes), fallback: 10)
    return rows.map {
      Instruction(step: $0.step, resource: $0.resource,
                  minutes: $0.minutes ?? ($0.resource == .cook || $0.resource == .wait ? prepEstimate : cookEstimate),
                  estimated: $0.minutes == nil)
    }
  }

  private static func estimate(total: Int, amounts: [Int?], fallback: Int) -> Int {
    let unknown = amounts.count - amounts.compactMap { $0 }.count
    guard unknown > 0, total > 0 else { return fallback }
    let remaining = min(total, 1440) - amounts.compactMap { $0 }.reduce(0, +)
    return remaining > 0 ? max(1, remaining / unknown) : fallback
  }
}
