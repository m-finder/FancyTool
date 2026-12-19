//
//  Rounder.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/8/23.
//

import AppKit
import Combine

@MainActor
final class Rounder {
  static let shared = Rounder()

  enum CornerPosition: CaseIterable { case topLeft, topRight, bottomLeft, bottomRight }

  private enum Display: Hashable {
    case id(CGDirectDisplayID)
    case screen(ObjectIdentifier)
  }

  private struct Corner: Hashable {
    let display: Display
    let position: CornerPosition
  }

  private var windows: [Corner: NSWindow] = [:]
  private var cancellables = Set<AnyCancellable>()
  private var remountTask: Task<Void, Never>?
  private var isMounted = false

  private init() {}

  // MARK: - 挂载
  func mount() {
    if !isMounted {
      isMounted = true
      setupObservers()
    }
    cancelRemount()
    rebuildWindows()
  }

  // MARK: - 卸载
  func unmount() {
    isMounted = false
    cancelRemount()
    cancellables.removeAll()
    windows.values.forEach { close($0) }
    windows.removeAll()
  }

  private func rebuildWindows(afterWake: Bool = false, radius: CGFloat = CGFloat(AppState.shared.radius)) {
    let cornerSize = radius * 2
    var active = Set<Corner>()
    for screen in NSScreen.screens {
      let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
      let display = id.map(Display.id) ?? .screen(ObjectIdentifier(screen))
      for position in CornerPosition.allCases {
        let key = Corner(display: display, position: position)
        guard active.insert(key).inserted else { continue }
        let origin = calculateOrigin(for: position, in: screen.frame, cornerSize: cornerSize)
        let rect = NSRect(origin: origin, size: NSSize(width: cornerSize, height: cornerSize))
        if let window = windows[key], let view = window.contentView as? RounderView {
          if window.frame != rect { window.setFrame(rect, display: false) }
          if view.radius != radius { view.radius = radius }
          if afterWake || !window.isVisible {
            window.orderFrontRegardless()
            view.needsDisplay = true
          }
          if !afterWake || (window.isVisible && window.isOnActiveSpace && window.frame == rect
              && window.screen == screen && window.backingScaleFactor == screen.backingScaleFactor) {
            continue
          }
        }
        if let old = windows[key] { close(old) }
        windows[key] = createWindow(frame: rect, screen: screen, position: position, radius: radius)
      }
    }
    guard windows.count != active.count else { return }
    for key in windows.keys.filter({ !active.contains($0) }) {
      if let window = windows.removeValue(forKey: key) { close(window) }
    }
  }

  private func close(_ window: NSWindow) {
    window.orderOut(nil)
    window.contentView = nil
    window.close()
  }

  // MARK: - 刷新
  func refresh(_ radius: CGFloat) {
    guard isMounted else { return }
    rebuildWindows(radius: radius)
  }

  // MARK: - Observers
  private func setupObservers() {
    // 屏幕参数变化
    NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
      .sink { [weak self] _ in self?.remountAfterDelay() }
      .store(in: &cancellables)

    // 空间切换（桌面/全屏）
    NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
      .sink { [weak self] _ in self?.remountAfterDelay(0.2) }
      .store(in: &cancellables)

    // 应用从后台到前台（有时唤醒后先切活跃）
    NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      .sink { [weak self] _ in self?.remountAfterDelay(0.2) }
      .store(in: &cancellables)

    // 睡眠/唤醒
    NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)
      .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification))
      .sink { [weak self] _ in self?.cancelRemount() }
      .store(in: &cancellables)

    NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification)
      .sink { [weak self] _ in self?.remountAfterDelay(0.3, retryAfterWake: true) }
      .store(in: &cancellables)

    // 作为兜底：系统唤醒
    NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
      .sink { [weak self] _ in self?.remountAfterDelay(0.3, retryAfterWake: true) }
      .store(in: &cancellables)
  }

  private func cancelRemount() {
    remountTask?.cancel()
    remountTask = nil
  }

  private func remountAfterDelay(_ delay: TimeInterval = 0.15, retryAfterWake: Bool = false) {
    guard isMounted else { return }
    if retryAfterWake {
      cancelRemount()
    } else {
      guard remountTask == nil else { return }
    }
    let delays = retryAfterWake ? [delay, 0.7, 1.0, 2.0] : [delay]
    remountTask = Task { [weak self] in
      for (index, delay) in delays.enumerated() {
        do {
          try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        } catch { return }
        guard !Task.isCancelled, let self, self.isMounted else { return }
        self.rebuildWindows(afterWake: retryAfterWake && index == delays.count - 1)
      }
      self?.remountTask = nil
    }
  }

  // MARK: - Window creation
  private func calculateOrigin(
    for position: CornerPosition,
    in frame: NSRect,
    cornerSize: CGFloat
  ) -> NSPoint {
    switch position {
    case .topLeft:     return NSPoint(x: frame.minX, y: frame.maxY - cornerSize)
    case .topRight:    return NSPoint(x: frame.maxX - cornerSize, y: frame.maxY - cornerSize)
    case .bottomLeft:  return NSPoint(x: frame.minX, y: frame.minY)
    case .bottomRight: return NSPoint(x: frame.maxX - cornerSize, y: frame.minY)
    }
  }

  private func createWindow(
    frame: NSRect,
    screen: NSScreen,
    position: CornerPosition,
    radius: CGFloat
  ) -> NSWindow {
    let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)

    configureWindow(window, frame: frame)

    let view = RounderView(frame: NSRect(origin: .zero, size: frame.size), radius: radius, cornerPosition: position)
    window.contentView = view
    window.orderFrontRegardless()
    return window
  }

  private func configureWindow(_ window: NSWindow, frame: NSRect) {
    window.isOpaque = false
    window.backgroundColor = .clear
    window.ignoresMouseEvents = true
    window.hasShadow = false
    window.level = .statusBar

    // 跨空间与全屏
    window.collectionBehavior = [
      .canJoinAllSpaces,
      .fullScreenAuxiliary,
      .ignoresCycle,
      .stationary
    ]

    window.setFrameOrigin(frame.origin)
    window.isReleasedWhenClosed = false
    window.hidesOnDeactivate = false
  }
}
