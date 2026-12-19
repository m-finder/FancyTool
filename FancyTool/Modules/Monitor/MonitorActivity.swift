import AppKit
import IOKit

@MainActor
final class MonitorActivity {
  private typealias Handler = @convention(block) @Sendable (UInt64, UInt64) -> Void
  private typealias Subscribe = @convention(c) (DispatchQueue, UInt32, @escaping Handler) -> UInt
  private typealias Unsubscribe = @convention(c) (UInt) -> Void
  private static let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
  private let changed: (Bool) -> Void
  private var cancel: (() -> Void)?
  private var deadline: Timer?
  private var localInput: Any?
  private var globalInput: Any?

  init(changed: @escaping (Bool) -> Void) {
    self.changed = changed
  }

  func start() {
    guard let library = Self.library,
          let subscribe = dlsym(library, "IOPMScheduleUserActivityLevelNotificationWithTimeout"),
          let unsubscribe = dlsym(library, "IOPMUnregisterNotification") else {
      checkIdle()
      return
    }
    let register = unsafeBitCast(subscribe, to: Subscribe.self)
    let unregister = unsafeBitCast(unsubscribe, to: Unsubscribe.self)
    let handle = register(.main, UInt32(RunnerState.napThreshold)) { [weak self] level, _ in
      MainActor.assumeIsolated {
        guard let self, self.cancel != nil else { return }
        self.changed(level & 1 == 0)
      }
    }
    guard handle != 0 else {
      checkIdle()
      return
    }
    cancel = { unregister(handle) }
  }

  func stop() {
    cancel?()
    cancel = nil
    deadline?.invalidate()
    deadline = nil
    removeInputMonitors()
  }

  private func checkIdle() {
    guard let anyInput = CGEventType(rawValue: .max) else { return }
    let elapsed = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    let delay = RunnerState.napThreshold - elapsed
    if delay > 0 {
      let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
        MainActor.assumeIsolated { self?.checkIdle() }
      }
      timer.tolerance = 2
      RunLoop.main.add(timer, forMode: .common)
      deadline = timer
      return
    }
    let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
    localInput = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
      MainActor.assumeIsolated { self?.resume() }
      return event
    }
    let globalEvents = CGPreflightListenEventAccess() ? events : events.subtracting(.keyDown)
    globalInput = NSEvent.addGlobalMonitorForEvents(matching: globalEvents) { [weak self] _ in
      MainActor.assumeIsolated { self?.resume() }
    }
    changed(true)
  }

  private func resume() {
    guard localInput != nil || globalInput != nil else { return }
    removeInputMonitors()
    changed(false)
    checkIdle()
  }

  private func removeInputMonitors() {
    if let localInput { NSEvent.removeMonitor(localInput) }
    if let globalInput { NSEvent.removeMonitor(globalInput) }
    localInput = nil
    globalInput = nil
  }
}
