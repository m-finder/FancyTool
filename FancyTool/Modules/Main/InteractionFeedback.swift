import AppKit
import Combine

@MainActor
enum InteractionFeedback {
  enum Event { case screenshotTaken, contentCopied, signatureChanged, volumeChanged, wifiChanged }
  static let events = PassthroughSubject<Event, Never>()
}

@MainActor
enum ClipboardEvents {
  private static var activation: AnyCancellable?
  private static var pending: Task<Void, Never>?
  private static var lastCount: Int?
  private static var companionEnabled = false
  static var onHistoryChange: ((Int) -> Void)? {
    didSet { updateObservation() }
  }

  static func setCompanionEnabled(_ enabled: Bool) {
    guard enabled != companionEnabled else { return }
    companionEnabled = enabled
    updateObservation()
  }

  private static func updateObservation() {
    guard companionEnabled || onHistoryChange != nil else {
      activation = nil
      pending?.cancel()
      pending = nil
      lastCount = nil
      return
    }
    guard lastCount == nil else { return }
    _ = installSignal
    lastCount = NSPasteboard.general.changeCount
    activation = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
      .receive(on: DispatchQueue.main)
      .sink { _ in checkNow() }
  }

  private static let installSignal: Void = {
    let selector = NSSelectorFromString("setChangeCount:")
    guard let cache = NSClassFromString("_CFPasteboardCache"),
          let method = class_getInstanceMethod(cache, selector),
          let encoding = method_getTypeEncoding(method), String(cString: encoding) == "v20@0:8i16"
    else { return }
    typealias Setter = @convention(c) (AnyObject, Selector, Int32) -> Void
    let original = unsafeBitCast(method_getImplementation(method), to: Setter.self)
    let setter: @convention(block) @Sendable (AnyObject, Int32) -> Void = { object, count in
      original(object, selector, count)
      if count == -1 { DispatchQueue.main.async { scheduleCheck() } }
    }
    method_setImplementation(method, imp_implementationWithBlock(setter))
  }()

  private static func scheduleCheck() {
    guard lastCount != nil, pending == nil else { return }
    pending = Task { @MainActor in
      let delays = [80, 220, 600]
      for delay in delays {
        do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
        guard !Task.isCancelled else { return }
        if readChange(acceptEmpty: delay == delays.last) { break }
      }
      pending = nil
    }
  }

  static func checkNow(screenshot: Bool = false) {
    if !readChange(screenshot: screenshot) { scheduleCheck() }
  }

  private static func readChange(screenshot: Bool = false, acceptEmpty: Bool = false) -> Bool {
    guard let lastCount else { return true }
    let board = NSPasteboard.general
    let count = board.changeCount
    guard count != lastCount else { return true }
    guard board.types?.isEmpty == false else {
      if acceptEmpty { self.lastCount = count }
      return acceptEmpty
    }
    self.lastCount = count
    onHistoryChange?(count)
    if companionEnabled && !screenshot { InteractionFeedback.events.send(.contentCopied) }
    return true
  }
}

struct CompanionWiFiSwitch {
  private var previousSSID: Data?
  private var wasConnected: Bool?

  mutating func joined(ssid: Data?, connected: Bool, notified: Bool) -> Bool {
    defer {
      if connected, let ssid { previousSSID = ssid }
      wasConnected = connected
    }
    guard let wasConnected, connected else { return false }
    if let previousSSID, let ssid { return previousSSID != ssid }
    return !wasConnected || notified || ssid != nil
  }
}
