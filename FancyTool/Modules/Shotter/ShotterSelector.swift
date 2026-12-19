import AppKit
import ApplicationServices
import CoreGraphics

@MainActor
final class ShotterSelector {
  var onComplete: ((ShotterCaptureSelection) -> Void)?
  var onCancel: (() -> Void)?
  private(set) var captureMode: ShotterCaptureSelection.Mode

  private var overlayWindows: [ShotterSelectionWindow] = []
  private var candidate: WindowCandidate?
  private var drag: ShotterGeometry.Drag?
  private var dragRect: NSRect?
  private var isMovingSelection = false
  private var mousePoint: NSPoint?
  private var isFinishing = false
  private var eventMonitor: Any?
  private var globalMouseMonitor: Any?

  private var lastWindowProbeUptime: TimeInterval = 0
  private var windowProbeInFlight = false
  private var windowProbeGeneration: UInt64 = 0
  private var cachedWindowEntries: [WindowListEntry] = []

  private let windowListProbeInterval: TimeInterval = 1 / 5

  init(mode: ShotterCaptureSelection.Mode = .image) {
    captureMode = mode
  }

  @discardableResult
  func start() -> Bool {
    guard overlayWindows.isEmpty, !NSScreen.screens.isEmpty else { return false }

    isFinishing = false
    candidate = nil
    drag = nil
    dragRect = nil
    isMovingSelection = false
    mousePoint = nil
    lastWindowProbeUptime = 0
    cachedWindowEntries = []
    windowProbeGeneration &+= 1
    windowProbeInFlight = false

    overlayWindows = NSScreen.screens.map { screen in
      let window = ShotterSelectionWindow(
        contentRect: screen.frame,
        styleMask: .borderless,
        backing: .buffered,
        defer: false,
        screen: screen
      )
      window.setFrame(screen.frame, display: true)
      window.isOpaque = false
      window.isReleasedWhenClosed = false
      window.backgroundColor = .clear
      window.hasShadow = false
      window.level = .screenSaver
      window.acceptsMouseMovedEvents = true
      window.ignoresMouseEvents = false
      window.hidesOnDeactivate = false
      window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
      window.contentView = ShotterSelectionView(frame: NSRect(origin: .zero, size: screen.frame.size), controller: self)
      window.onCancel = { [weak self] in
        self?.cancel()
      }
      return window
    }

    installInputMonitoring()
    NSApp.activate(ignoringOtherApps: true)
    overlayWindows.forEach { $0.orderFrontRegardless() }
    makeOverlayKey(at: NSEvent.mouseLocation)
    selectionCursor.set()
    handleMouseMoved(to: NSEvent.mouseLocation)
    return !overlayWindows.isEmpty
  }

  func cancel() {
    guard !isFinishing else { return }
    isFinishing = true
    let cancellation = onCancel
    onCancel = nil
    onComplete = nil
    closeOverlay()
    DispatchQueue.main.async {
      cancellation?()
    }
  }

  func handleMouseDown(at point: NSPoint) {
    guard !isFinishing else { return }
    makeOverlayKey(at: point)
    drag = ShotterGeometry.Drag(at: point)
    dragRect = nil
    isMovingSelection = false
    mousePoint = point
    // Use the last completed background window snapshot. A window server or
    // accessibility request must never hold the main thread during selection.
    redraw()
  }

  func handleMouseDragged(to point: NSPoint) {
    guard var drag, !isFinishing else { return }
    mousePoint = point
    drag.update(to: point, square: NSEvent.modifierFlags.contains(.shift), moving: isMovingSelection)
    self.drag = drag
    let rect = drag.rect
    // Once dragging has replaced the hovered window, keep the preview in
    // sync even when the pointer returns to a tiny or empty selection.
    if dragRect != nil || rect.width > 4 || rect.height > 4 {
      candidate = nil
      dragRect = rect
    }
    selectionCursor.set()
    redraw()
  }

  func handleMouseUp(at point: NSPoint) {
    guard drag != nil, !isFinishing else { return }
    handleMouseDragged(to: point)
    guard let rect = drag?.rect else { return }
    let selection: ShotterCaptureSelection?

    if rect.width > 4 && rect.height > 4 {
      selection = ShotterCaptureSelection(rect: rect, windowID: nil)
    } else if let candidate {
      selection = ShotterCaptureSelection(rect: candidate.rect, windowID: candidate.id)
    } else {
      selection = nil
    }

    guard let selection else {
      drag = nil
      dragRect = nil
      isMovingSelection = false
      refreshWindowCandidate(at: point, immediately: true)
      redraw()
      return
    }
    finish(with: selection)
  }

  func handleMouseMoved(to point: NSPoint) {
    guard drag == nil, !isFinishing, mousePoint != point else { return }
    mousePoint = point
    selectionCursor.set()
    redraw()
    refreshWindowCandidate(at: point)
  }

  func handleMouseEvent(_ event: NSEvent) {
    let point: NSPoint
    if let window = event.window {
      point = window.convertPoint(toScreen: event.locationInWindow)
    } else if let cgEvent = event.cgEvent {
      point = ShotterCoordinateSpace.boundingAppKitRect(
        fromQuartz: CGRect(origin: cgEvent.location, size: .zero)).origin
    } else {
      point = event.locationInWindow
    }
    switch event.type {
    case .leftMouseDown: handleMouseDown(at: point)
    case .leftMouseDragged: handleMouseDragged(to: point)
    case .leftMouseUp: handleMouseUp(at: point)
    case .mouseMoved: handleMouseMoved(to: point)
    default: break
    }
  }

  var selectionCursor: NSCursor {
    isMovingSelection ? .closedHand : .crosshair
  }

  fileprivate enum Hint {
    case scrolling, moving, dragging, window, region

    var title: String {
      switch self {
      case .scrolling: String(localized: "Scrolling screenshot · Select the area to scroll")
      case .moving: String(localized: "Move selection · Release Space to resize")
      case .dragging: String(localized: "Release to capture")
      case .window: String(localized: "Click window or drag a region")
      case .region: String(localized: "Drag to select a region")
      }
    }
  }

  private var selectionHint: Hint {
    if captureMode == .scrolling { return .scrolling }
    if isMovingSelection { return .moving }
    if dragRect != nil { return .dragging }
    return candidate == nil ? .region : .window
  }

  var selectedPixelSize: CGSize? {
    guard let rect = dragRect ?? candidate?.rect, !rect.isEmpty else { return nil }
    let screens: [NSScreen]
    if dragRect == nil, let screen = ShotterCoordinateSpace.screen(for: rect) {
      // A single-window capture follows its host display's native scale.
      screens = [screen]
    } else {
      screens = NSScreen.screens
    }
    return ShotterGeometry.pixelSize(for: rect, screens: screens.map {
      .init(frame: $0.frame, scale: $0.backingScaleFactor)
    })
  }

  @discardableResult
  func handleKeyDown(_ event: NSEvent) -> Bool {
    guard !isFinishing else { return false }
    switch event.keyCode {
    case 53:
      cancel()
      return true
    case 36, 76:
      guard let screen = ShotterCoordinateSpace.screen(containing: NSEvent.mouseLocation) else { return true }
      finish(with: ShotterCaptureSelection(rect: screen.frame, windowID: nil))
      return true
    case 49:
      if dragRect != nil, !isMovingSelection {
        handleMouseDragged(to: NSEvent.mouseLocation)
        isMovingSelection = true
        selectionCursor.set()
        redraw()
      }
      return true
    case 1 where event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty:
      // Repeats belong to this shortcut too; forwarding them to AppKit rings
      // the system bell and must not toggle the mode back and forth.
      if !event.isARepeat {
        captureMode = captureMode == .image ? .scrolling : .image
        redraw()
      }
      return true
    default:
      return false
    }
  }

  private func handleSpaceReleased() {
    guard isMovingSelection else { return }
    handleMouseDragged(to: NSEvent.mouseLocation)
    isMovingSelection = false
    selectionCursor.set()
    redraw()
  }

  private func installInputMonitoring() {
    eventMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved, .keyDown, .keyUp, .flagsChanged]
    ) { [weak self] event in
      guard let self, !self.isFinishing else { return event }

      switch event.type {
      case .leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved:
        self.handleMouseEvent(event)
        return nil
      case .keyDown where self.handleKeyDown(event):
        return nil
      case .keyUp where event.keyCode == 49:
        self.handleSpaceReleased()
        return nil
      case .flagsChanged:
        if self.drag != nil { self.handleMouseDragged(to: NSEvent.mouseLocation) }
        return event
      default:
        return event
      }
    }

    globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved]
    ) { [weak self] event in
      guard let self, !self.isFinishing else { return }
      self.handleMouseEvent(event)
    }
  }

  private func finish(with selection: ShotterCaptureSelection) {
    isFinishing = true
    let completion = onComplete
    onComplete = nil
    onCancel = nil
    closeOverlay()
    let center = NSPoint(x: selection.rect.midX, y: selection.rect.midY)
    let quartzCenter = ShotterCoordinateSpace.quartzPoint(fromAppKit: center)
    let target = selection.windowID.flatMap { id in cachedWindowEntries.first { $0.id == id } }
      ?? cachedWindowEntries.first { $0.quartzRect.contains(quartzCenter) }
    let selection = ShotterCaptureSelection(rect: selection.rect, windowID: selection.windowID,
                                           mode: captureMode, targetProcessID: target?.processID)
    DispatchQueue.main.async {
      completion?(selection)
    }
  }

  private func closeOverlay() {
    if let eventMonitor {
      NSEvent.removeMonitor(eventMonitor)
      self.eventMonitor = nil
    }
    if let globalMouseMonitor {
      NSEvent.removeMonitor(globalMouseMonitor)
      self.globalMouseMonitor = nil
    }
    windowProbeGeneration &+= 1
    windowProbeInFlight = false
    let windows = overlayWindows
    overlayWindows.removeAll()
    windows.forEach { $0.orderOut(nil) }
    DispatchQueue.main.async {
      windows.forEach { $0.close() }
    }
    NSCursor.arrow.set()
  }

  private func redraw() {
    let selection = dragRect ?? candidate?.rect
    for window in overlayWindows {
      guard let view = window.contentView as? ShotterSelectionView else { continue }
      let frame = window.frame
      // Draw the full global outline, letting each view clip it. A selection
      // spanning displays must not acquire false corners at a display seam.
      let rect = selection?.offsetBy(dx: -frame.minX, dy: -frame.minY)
      let point = mousePoint.flatMap { frame.contains($0) ? NSPoint(x: $0.x - frame.minX, y: $0.y - frame.minY) : nil }
      view.update(selection: rect, point: point, hint: selectionHint)
    }
  }

  private func makeOverlayKey(at point: NSPoint) {
    guard let window = overlayWindows.first(where: { NSMouseInRect(point, $0.frame, false) }) else { return }
    if window.isKeyWindow { return }
    window.makeKey()
    window.makeFirstResponder(window.contentView)
  }

  private func refreshWindowCandidate(at point: NSPoint, immediately: Bool = false) {
    guard drag == nil, !isFinishing else { return }
    let now = ProcessInfo.processInfo.systemUptime
    guard !windowProbeInFlight,
          immediately || now - lastWindowProbeUptime >= windowListProbeInterval else { return }

    lastWindowProbeUptime = now
    windowProbeInFlight = true
    let generation = windowProbeGeneration
    let overlayIDs = Set(overlayWindows.map { CGWindowID($0.windowNumber) })
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let entries = Self.queryWindowEntries(excluding: overlayIDs)
      DispatchQueue.main.async { [weak self] in
        guard let self, !self.isFinishing, self.windowProbeGeneration == generation else { return }
        self.windowProbeInFlight = false
        self.cachedWindowEntries = entries
        guard self.drag == nil, let point = self.mousePoint else { return }
        let newCandidate = self.windowListCandidate(at: ShotterCoordinateSpace.quartzPoint(fromAppKit: point))
        if newCandidate?.id != self.candidate?.id || newCandidate?.rect != self.candidate?.rect {
          self.candidate = newCandidate
          self.redraw()
        }
      }
    }
  }

  private struct WindowCandidate {
    let id: CGWindowID?
    let rect: NSRect
  }

  private struct WindowListEntry: Sendable {
    let id: CGWindowID
    let quartzRect: CGRect
    let processID: pid_t
  }

  private func windowListCandidate(at quartzPoint: CGPoint) -> WindowCandidate? {
    // The snapshot is already ordered front to back. It is never refreshed
    // synchronously from a mouse or keyboard event.
    guard let entry = cachedWindowEntries.first(where: { $0.quartzRect.contains(quartzPoint) }) else { return nil }
    return WindowCandidate(id: entry.id,
      rect: ShotterCoordinateSpace.boundingAppKitRect(fromQuartz: entry.quartzRect))
  }

  nonisolated private static func queryWindowEntries(excluding overlayIDs: Set<CGWindowID>) -> [WindowListEntry] {
    guard let infos = CGWindowListCopyWindowInfo(
      [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
    ) as? [[String: Any]] else { return [] }
    // FancyTool's own normal windows are selectable; only the overlays are excluded.
    return infos.compactMap { info in
      guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
            let bounds = info[kCGWindowBounds as String] as? NSDictionary,
            let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 24, rect.height > 24,
            let id = info[kCGWindowNumber as String] as? CGWindowID,
            let processID = info[kCGWindowOwnerPID as String] as? pid_t,
            !overlayIDs.contains(id),
            (info[kCGWindowAlpha as String] as? CGFloat ?? 1) > 0.01 else { return nil }
      return WindowListEntry(id: id, quartzRect: rect, processID: processID)
    }
  }
}

@MainActor
private final class ShotterSelectionWindow: NSPanel {
  var onCancel: (() -> Void)?

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  override func cancelOperation(_ sender: Any?) {
    onCancel?()
  }
}

@MainActor
private final class ShotterSelectionView: NSView {
  private struct ShortcutLayout {
    let key: String
    let label: String
    let textWidth: CGFloat
    let keyWidth: CGFloat
    let labelWidth: CGFloat
  }

  private struct HintLayout {
    let title: String
    let titleWidth: CGFloat
    let shortcuts: [ShortcutLayout]
    let rowWidth: CGFloat
    let frame: NSRect
  }

  private weak var controller: ShotterSelector?
  private var trackingArea: NSTrackingArea?
  private var selection: NSRect?
  private var hint: ShotterSelector.Hint?
  private var hintLayout: HintLayout?
  private var badge: (text: NSString, frame: NSRect)?
  private static let shadowMargin: CGFloat = 32
  private static let cornerLength: CGFloat = 13

  init(frame: NSRect, controller: ShotterSelector) {
    self.controller = controller
    super.init(frame: frame)
    autoresizingMask = [.width, .height]
    wantsLayer = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override var acceptsFirstResponder: Bool { true }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()

    if let trackingArea {
      removeTrackingArea(trackingArea)
    }

    let trackingArea = NSTrackingArea(
      rect: bounds,
      options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .inVisibleRect],
      owner: self,
      userInfo: nil
    )
    addTrackingArea(trackingArea)
    self.trackingArea = trackingArea
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: controller?.selectionCursor ?? .crosshair)
  }

  func update(selection newRect: NSRect?, point: NSPoint?, hint newHint: ShotterSelector.Hint) {
    let changed = selection != newRect
    if changed {
      invalidateSelection(from: selection, to: newRect)
      selection = newRect
    }
    let nextHint = point == nil ? nil : newHint
    let hintChanged = hint != nextHint
    if hintChanged {
      if let hintLayout { invalidatePlate(hintLayout.frame) }
      hint = nextHint
      hintLayout = nextHint.map { layoutHints($0) }
      if let hintLayout { invalidatePlate(hintLayout.frame) }
    }
    let previous = badge
    if let point, let hintLayout, newRect != nil {
      if changed || hintChanged || badge == nil {
        badge = controller?.selectedPixelSize.map { sizeBadge($0) }
      }
      if let frame = badge?.frame {
        badge?.frame = badgeFrame(width: frame.width, near: point, avoiding: hintLayout.frame)
      }
    } else {
      badge = nil
    }
    if previous?.frame != badge?.frame || previous?.text != badge?.text {
      if let previous { invalidatePlate(previous.frame) }
      if let badge { invalidatePlate(badge.frame) }
    }
  }

  private func invalidatePlate(_ rect: NSRect) {
    setNeedsDisplay(rect.insetBy(dx: -Self.shadowMargin, dy: -Self.shadowMargin))
  }

  private func invalidateSelection(from old: NSRect?, to new: NSRect?) {
    func invalidate(_ rect: NSRect) {
      let dirty = rect.insetBy(dx: -2, dy: -2).intersection(bounds)
      if !dirty.isEmpty { setNeedsDisplay(dirty) }
    }
    guard let old, let new, old.intersects(bounds), new.intersects(bounds), old.intersects(new),
          min(old.width, old.height, new.width, new.height) >= 3 * Self.cornerLength else {
      if let old, old.intersects(bounds) { invalidate(old) }
      if let new, new.intersects(bounds) { invalidate(new) }
      return
    }
    let outer = old.union(new)
    let margin = Self.cornerLength
    for (a, b) in [(old.minX, new.minX), (old.maxX, new.maxX)] where a != b {
      invalidate(NSRect(x: min(a, b) - margin, y: outer.minY, width: abs(a - b) + 2 * margin, height: outer.height))
    }
    for (a, b) in [(old.minY, new.minY), (old.maxY, new.maxY)] where a != b {
      invalidate(NSRect(x: outer.minX, y: min(a, b) - margin, width: outer.width, height: abs(a - b) + 2 * margin))
    }
  }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.black.withAlphaComponent(0.20).setFill()
    dirtyRect.fill(using: .copy)

    if let rect = selection, rect.intersects(bounds), rect.insetBy(dx: -2, dy: -2).intersects(dirtyRect) {
      NSColor.clear.setFill()
      rect.fill(using: .copy)
      drawSelectionOutline(rect)
    }

    let expanded = dirtyRect.insetBy(dx: -Self.shadowMargin, dy: -Self.shadowMargin)
    if let hintLayout, hintLayout.frame.intersects(expanded) { drawHints(hintLayout) }
    if let badge, badge.frame.intersects(expanded) {
      drawPlate(badge.frame, cornerRadius: 8)
      badge.text.draw(at: NSPoint(x: badge.frame.minX + 11, y: badge.frame.minY + 7), withAttributes: Self.badgeAttributes)
    }
  }

  private func drawSelectionOutline(_ rect: NSRect) {
    let outline = NSBezierPath(rect: rect)
    NSColor.black.withAlphaComponent(0.32).setStroke()
    outline.lineWidth = 3
    outline.stroke()
    NSColor.controlAccentColor.withAlphaComponent(0.95).setStroke()
    outline.lineWidth = 1
    outline.stroke()

    let length = min(Self.cornerLength, min(rect.width, rect.height) / 3)
    guard length > 1 else { return }
    let path = NSBezierPath()
    for (x, directionX) in [(rect.minX, CGFloat(1)), (rect.maxX, CGFloat(-1))] {
      for (y, directionY) in [(rect.minY, CGFloat(1)), (rect.maxY, CGFloat(-1))] {
        path.move(to: NSPoint(x: x + length * directionX, y: y))
        path.line(to: NSPoint(x: x, y: y))
        path.line(to: NSPoint(x: x, y: y + length * directionY))
      }
    }
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.lineWidth = 2
    NSColor.white.setStroke()
    path.stroke()
  }

  private static let titleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 11, weight: .medium),
    .foregroundColor: NSColor.white
  ]
  private static let labelAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 10),
    .foregroundColor: NSColor.white.withAlphaComponent(0.78)
  ]
  private static let keyAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium),
    .foregroundColor: NSColor.white
  ]
  private static let badgeAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
    .foregroundColor: NSColor.white
  ]

  private func layoutHints(_ hint: ShotterSelector.Hint) -> HintLayout {
    let shortcuts = [
      ("Shift", String(localized: "Square")),
      ("Space", String(localized: "Move")),
      ("Return", String(localized: "Capture this screen")),
      ("S", hint == .scrolling ? String(localized: "Normal screenshot") : String(localized: "Scrolling screenshot")),
      ("Esc", String(localized: "Cancel"))
    ]
    let items = shortcuts.map { key, label in
      let keySize = (key as NSString).size(withAttributes: Self.keyAttributes)
      let labelWidth = (label as NSString).size(withAttributes: Self.labelAttributes).width
      return ShortcutLayout(key: key, label: label, textWidth: keySize.width,
                            keyWidth: max(18, keySize.width + 10), labelWidth: labelWidth)
    }
    let rowWidth = items.reduce(CGFloat(0)) { $0 + $1.keyWidth + 5 + $1.labelWidth } + 14 * CGFloat(items.count - 1)
    let title = hint.title
    let titleSize = (title as NSString).size(withAttributes: Self.titleAttributes)
    let width = min(bounds.width - 24, max(rowWidth, titleSize.width) + 28)
    let frame = NSRect(x: bounds.midX - width / 2, y: bounds.minY + 22, width: width, height: 58)
    return HintLayout(title: title, titleWidth: titleSize.width, shortcuts: items, rowWidth: rowWidth, frame: frame)
  }

  private func drawHints(_ layout: HintLayout) {
    let frame = layout.frame
    drawPlate(frame, cornerRadius: 13)
    (layout.title as NSString).draw(at: NSPoint(x: frame.midX - layout.titleWidth / 2, y: frame.minY + 34),
                                    withAttributes: Self.titleAttributes)

    // Keep the shortcut row legible on small displays as well as wide monitors.
    let scale = min(1, (frame.width - 28) / max(1, layout.rowWidth))
    NSGraphicsContext.saveGraphicsState()
    let transform = NSAffineTransform()
    transform.translateX(by: frame.midX - layout.rowWidth * scale / 2, yBy: frame.minY + 10)
    transform.scale(by: scale)
    transform.concat()
    var x: CGFloat = 0
    for shortcut in layout.shortcuts {
      let keyFrame = NSRect(x: x, y: 0, width: shortcut.keyWidth, height: 18)
      NSColor.white.withAlphaComponent(0.12).setFill()
      NSBezierPath(roundedRect: keyFrame, xRadius: 4, yRadius: 4).fill()
      (shortcut.key as NSString).draw(at: NSPoint(x: keyFrame.midX - shortcut.textWidth / 2, y: 3),
                                      withAttributes: Self.keyAttributes)
      (shortcut.label as NSString).draw(at: NSPoint(x: keyFrame.maxX + 5, y: 3), withAttributes: Self.labelAttributes)
      x += shortcut.keyWidth + 5 + shortcut.labelWidth + 14
    }
    NSGraphicsContext.restoreGraphicsState()
  }

  private func sizeBadge(_ size: CGSize) -> (text: NSString, frame: NSRect) {
    let text = "\(Int(size.width)) × \(Int(size.height)) px" as NSString
    let textSize = text.size(withAttributes: Self.badgeAttributes)
    let width = textSize.width + 22
    return (text, NSRect(x: 0, y: 0, width: width, height: 27))
  }

  private func badgeFrame(width: CGFloat, near point: NSPoint, avoiding hintFrame: NSRect) -> NSRect {
    let height: CGFloat = 27
    var frame = NSRect(x: min(max(bounds.minX + 12, point.x + 16), bounds.maxX - width - 12),
                       y: min(max(bounds.minY + 12, point.y - 42), bounds.maxY - height - 12),
                       width: width, height: height)
    if frame.intersects(hintFrame.insetBy(dx: -6, dy: -6)) {
      frame.origin.y = hintFrame.maxY + 9
    }
    return frame
  }

  private func drawPlate(_ frame: NSRect, cornerRadius: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    shadow.shadowBlurRadius = 14
    shadow.shadowOffset = NSSize(width: 0, height: -3)
    shadow.set()
    NSColor(calibratedWhite: 0.08, alpha: 0.94).setFill()
    let plate = NSBezierPath(roundedRect: frame, xRadius: cornerRadius, yRadius: cornerRadius)
    plate.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.14).setStroke()
    plate.lineWidth = 0.5
    plate.stroke()
  }

  override func mouseDown(with event: NSEvent) {
    controller?.handleMouseEvent(event)
  }

  override func mouseDragged(with event: NSEvent) {
    controller?.handleMouseEvent(event)
  }

  override func mouseUp(with event: NSEvent) {
    controller?.handleMouseEvent(event)
  }

  override func mouseMoved(with event: NSEvent) {
    controller?.handleMouseEvent(event)
  }

  override func cursorUpdate(with event: NSEvent) {
    controller?.selectionCursor.set()
    controller?.handleMouseMoved(to: NSEvent.mouseLocation)
  }

  override func mouseEntered(with event: NSEvent) {
    controller?.selectionCursor.set()
    controller?.handleMouseMoved(to: NSEvent.mouseLocation)
  }

  override func keyDown(with event: NSEvent) {
    if controller?.handleKeyDown(event) == true { return }
    super.keyDown(with: event)
  }
}
