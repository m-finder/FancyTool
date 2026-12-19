import Foundation

enum RunnerPlayback {
  static func rate(cpu: Double, lowPower: Bool) -> Double {
    let usage = cpu.isFinite ? min(100, max(0, cpu)) : 0
    return (0.75 + usage / 100 * 0.75) * (lowPower ? 0.5 : 1)
  }

  static func smoothedRate(current: Double, target: Double, elapsed: TimeInterval) -> Double {
    guard elapsed.isFinite, elapsed > 0 else { return current }
    // Ease into load changes over 1.5 seconds without resetting the animation.
    return current + (target - current) * (1 - exp(-elapsed / 1.5))
  }
}

enum RunnerState: CaseIterable {
  case running, eating, lowBattery, sleeping, wifiOff
  case petting, spinning, happy, cheering, fetching, photographing, barking
  case burping, waking, confused, surfing, heart

  static let lowBatteryRange = 0.0...0.2
  static let napThreshold: TimeInterval = 120

  static func resolve(
    isCharging: Bool,
    displaySleeping: Bool,
    batteryLevel: Double? = nil,
    idleDuration: TimeInterval = 0,
    wifiPowered: Bool? = nil
  ) -> Self {
    if displaySleeping || (idleDuration.isFinite && idleDuration >= napThreshold) { return .sleeping }
    if wifiPowered == false { return .wifiOff }
    if isCharging { return .eating }
    if let batteryLevel, lowBatteryRange.contains(batteryLevel) { return .lowBattery }
    return .running
  }

  static let transitionDuration: TimeInterval = 0.72

  var frameCount: Int { RunnerArt.sequence(for: self).count }
  var loops: Bool { self == .running || self == .eating || self == .sleeping || self == .wifiOff }
  var isReaction: Bool { !loops && self != .lowBattery }
  var cycleDuration: TimeInterval { Double(frameCount) * frameDuration }

  var frameDuration: TimeInterval {
    switch self {
    case .running, .eating: 0.09
    case .lowBattery, .sleeping: 0.2
    case .spinning: 0.8 / Double(frameCount)
    case .petting, .happy, .cheering, .fetching, .photographing, .surfing, .heart: 0.06
    case .barking: 0.07
    case .burping, .waking, .confused, .wifiOff: 0.08
    }
  }

  var title: String {
    switch self {
    case .running: String(localized: "Running")
    case .eating: String(localized: "Eating")
    case .lowBattery: String(localized: "Low battery")
    case .sleeping: String(localized: "Taking a nap")
    case .petting: String(localized: "Head pats")
    case .spinning: String(localized: "Spinning!")
    case .happy, .cheering: String(localized: "Happy hops")
    case .fetching: String(localized: "Fetching a copy")
    case .photographing: String(localized: "Taking a screenshot")
    case .barking: String(localized: "Barking")
    case .burping: String(localized: "A satisfied burp")
    case .waking: String(localized: "Stretching and wagging")
    case .confused, .wifiOff: String(localized: "Puzzled head tilt")
    case .surfing: String(localized: "Surfing")
    case .heart: String(localized: "Making a heart")
    }
  }
}

struct RunnerBehavior {
  private static let hopInterval: TimeInterval = 5
  private(set) var state: RunnerState = .running
  private(set) var repeatCount = 1
  var duration: TimeInterval { state.cycleDuration * Double(repeatCount) }
  private var stateSince: TimeInterval = 0
  private var pendingReactions: [RunnerState] = []
  private var waitingForStartupHops = true
  private var startupHopsPending = false
  private var nextHopCheck = Self.hopInterval
  private var previousPower: (pluggedIn: Bool, charging: Bool, full: Bool)?

  mutating func requestStartupHops() {
    guard waitingForStartupHops else { return }
    waitingForStartupHops = false
    startupHopsPending = true
  }

  mutating func observePower(batteryLevel: Double?, isPluggedIn: Bool, isCharging: Bool) {
    guard let batteryLevel, (0...1).contains(batteryLevel) else {
      previousPower = nil
      return
    }
    let full = batteryLevel == 1
    defer { previousPower = (isPluggedIn, isCharging, full) }
    guard let previousPower, isPluggedIn else { return }
    let connectedWhenLow = !previousPower.pluggedIn && RunnerState.lowBatteryRange.contains(batteryLevel)
    if full && !previousPower.full {
      requestReaction(.burping)
    } else if connectedWhenLow || (!previousPower.charging && isCharging) {
      requestReaction(.cheering)
    }
  }

  mutating func requestGreeting() {
    requestReaction(Bool.random() ? .petting : .spinning)
  }

  mutating func requestReaction(_ action: RunnerState) {
    guard action.isReaction, action != .happy, !pendingReactions.contains(action) else { return }
    if action == .barking {
      pendingReactions.insert(action, at: 0)
    } else if state != action {
      pendingReactions.append(action)
    }
  }

  mutating func update(
    at time: TimeInterval, isCharging: Bool,
    displaySleeping: Bool, batteryLevel: Double? = nil, idleDuration: TimeInterval = 0,
    isMuted: Bool = false, wifiPowered: Bool? = nil
  ) -> RunnerState {
    guard time.isFinite, time >= 0 else { return state }
    let systemState = RunnerState.resolve(
      isCharging: isCharging, displaySleeping: displaySleeping,
      batteryLevel: batteryLevel, idleDuration: idleDuration, wifiPowered: wifiPowered
    )
    if isMuted { pendingReactions.removeAll { $0 == .barking } }
    let interrupt = state == .barking ? isMuted : pendingReactions.first == .barking
    if displaySleeping {
      previousPower = nil
      pendingReactions.removeAll()
      enter(.sleeping, at: time)
    } else if !interrupt, state.isReaction, time - stateSince < duration,
      state != .happy || (pendingReactions.isEmpty && (repeatCount > 1 || systemState == .running))
    {
      return state
    } else if !pendingReactions.isEmpty {
      enter(pendingReactions.removeFirst(), at: time)
    } else if startupHopsPending && systemState != .sleeping {
      startupHopsPending = false
      enter(.happy, at: time, repeatCount: 2)
    } else if !waitingForStartupHops, state == .running && systemState == .running && time >= nextHopCheck {
      nextHopCheck = time + Self.hopInterval
      if Int.random(in: 0..<2) == 0 { enter(.happy, at: time) }
    } else {
      enter(systemState, at: time)
    }
    return state
  }

  private mutating func enter(_ next: RunnerState, at time: TimeInterval, repeatCount: Int = 1) {
    guard next != state || next == .barking else { return }
    state = next
    stateSince = time
    self.repeatCount = repeatCount
    if next == .running { nextHopCheck = time + Self.hopInterval }
  }
}
