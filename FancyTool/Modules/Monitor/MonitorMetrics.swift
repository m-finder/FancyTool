import AppKit
import Combine
import IOKit.ps
import SystemInfoKit

struct MonitorDemand: Equatable, Sendable {
  var monitor = false
  var panel = false
  var cpu = false
  var memory = false
  var storage = false
  var network = false
  var battery = false
  var companion = false
  var animatedRunner = false
  var suspended = false

  var isActive: Bool { requests.values.contains(true) }

  private var live: Bool { monitor && (panel || cpu || memory || network) }

  var interval: TimeInterval? {
    guard !suspended else { return nil }
    if live || animatedRunner { return MonitorHistory.sampleInterval }
    return monitor && storage ? 60 : nil
  }

  var requests: [SystemInfoType: Bool] {
    [.cpu: !suspended && ((monitor && (cpu || panel)) || (live && companion) || animatedRunner),
     .battery: !suspended && ((monitor && (battery || panel)) || companion),
     .memory: !suspended && monitor && (memory || panel),
     .storage: !suspended && monitor && (storage || panel),
     .network: !suspended && monitor && (network || panel)]
  }
}

/// Live measurements are separate from preferences, so a sample never refreshes
/// unrelated settings, clipboard cards or signature views.
@MainActor
final class MonitorMetrics: ObservableObject {
  static let shared = MonitorMetrics()

  @Published var bundle: SystemInfoBundle?
  @Published private(set) var userIdle = false
  private(set) var isPluggedIn = false
  private(set) var history = MonitorHistory()
  private(set) var sampleSequence: UInt64 = 0
  private var demand = MonitorDemand()
  private var sampler: MonitorSampler?
  private var generation: UInt64 = 0
  private var powerSource: CFRunLoopSource?
  private var subscriptions = Set<AnyCancellable>()
  private var runnerCatalogSubscription: AnyCancellable?
  private var displaySleeping = false
  private var systemSleeping = false
  private var activity: MonitorActivity?
  private var monitorPanelVisible = false

  func start() {
    guard subscriptions.isEmpty else { return }
    AppState.shared.objectWillChange
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.updateDemand() }
      .store(in: &subscriptions)

    let workspace = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                 NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
      workspace.publisher(for: name)
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
          guard let self else { return }
          switch name {
          case NSWorkspace.screensDidSleepNotification: self.displaySleeping = true
          case NSWorkspace.screensDidWakeNotification: self.displaySleeping = false
          case NSWorkspace.willSleepNotification: self.systemSleeping = true
          default: self.systemSleeping = false
          }
          self.updateDemand()
        }
        .store(in: &subscriptions)
    }
    workspace.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
      .merge(with: NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange))
      // Power-state notifications arrive on a system worker queue. Deliver
      // them on main before entering this MainActor-isolated subscriber.
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.updateDemand() }
      .store(in: &subscriptions)
    updateDemand()
  }

  func setMonitorPanelVisible(_ visible: Bool) {
    guard monitorPanelVisible != visible else { return }
    monitorPanelVisible = visible
    updateDemand()
  }

  private func updateDemand() {
    let state = AppState.shared
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let runnerNeedsSampling: Bool
    if !state.runnerCompanion, !state.runnerID.isEmpty,
       !reduceMotion, !ProcessInfo.processInfo.isLowPowerModeEnabled {
      let catalog = RunnerCatalog.shared
      if runnerCatalogSubscription == nil {
        runnerCatalogSubscription = catalog.$cachedRunners
          .dropFirst()
          .receive(on: DispatchQueue.main)
          .sink { [weak self] _ in self?.updateDemand() }
      }
      runnerNeedsSampling = (catalog.runner(id: state.runnerID)?.frameNumber ?? 0) > 1
    } else {
      runnerCatalogSubscription = nil
      runnerNeedsSampling = false
    }
    let companion = state.runnerCompanion && !reduceMotion
    let needsActivity = state.showMonitor || companion || runnerNeedsSampling
    if needsActivity, activity == nil {
      activity = MonitorActivity { [weak self] idle in
        guard let self, self.userIdle != idle else { return }
        self.userIdle = idle
        self.updateDemand()
      }
      activity?.start()
    } else if !needsActivity, let activity {
      activity.stop()
      self.activity = nil
      userIdle = false
    }
    let next = MonitorDemand(
      monitor: state.showMonitor, panel: monitorPanelVisible,
      cpu: state.showCPU, memory: state.showMemory, storage: state.showStorage,
      network: state.showNetwork, battery: state.showBattery,
      companion: companion,
      animatedRunner: runnerNeedsSampling,
      suspended: displaySleeping || systemSleeping || userIdle
    )
    guard next != demand else { return }
    let previous = demand
    demand = next
    // Opening a panel or changing a consumer need not restart sampling when
    // the same measurements are already being collected.
    let requests = next.requests
    guard requests != previous.requests || next.interval != previous.interval else { return }
    generation &+= 1
    observePowerChanges(requests[.battery] == true)
    if !next.isActive {
      sampler?.stop()
      sampler = nil
      return
    }
    if sampler == nil {
      sampler = MonitorSampler { [weak self] update, generation in
        guard let self, self.generation == generation else { return }
        self.receive(update)
      }
    }
    sampler?.configure(next, generation: generation)
  }

  private func observePowerChanges(_ enabled: Bool) {
    guard enabled != (powerSource != nil) else { return }
    if !enabled {
      if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
      powerSource = nil
      return
    }
    powerSource = IOPSNotificationCreateRunLoopSource({ context in
      guard let context else { return }
      MainActor.assumeIsolated {
        Unmanaged<MonitorMetrics>.fromOpaque(context).takeUnretainedValue().sampler?.batteryChanged()
      }
    }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
    if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
  }

  private func receive(_ update: MonitorUpdate) {
    guard demand.isActive else { return }
    switch update {
    case .sample(let snapshot, let recordsHistory, let pluggedIn):
      if recordsHistory {
        if demand.monitor { history.append(snapshot) }
        sampleSequence &+= 1
      }
      isPluggedIn = pluggedIn
      bundle = snapshot
    case .battery(let battery):
      // Power notifications must not resample CPU/network, add extra chart
      // points, or shorten the network counter's measurement interval.
      guard demand.requests[.battery] == true, var snapshot = bundle else { return }
      snapshot.batteryInfo = battery?.info
      isPluggedIn = battery?.isPluggedIn == true
      bundle = snapshot
    }
  }

  func stop() {
    subscriptions.removeAll()
    activity?.stop()
    activity = nil
    runnerCatalogSubscription = nil
    if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
    powerSource = nil
    generation &+= 1
    demand = MonitorDemand()
    sampler?.stop()
    sampler = nil
  }
}
