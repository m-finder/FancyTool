//
//  PasterWindow.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/7/19.
//

import AppKit
import SwiftUI

@MainActor
final class PasterWindow: NSWindow, NSWindowDelegate {
  var keyMonitor: Any?

  func dismiss() {
    if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    keyMonitor = nil
    contentView = nil
    orderOut(nil)
  }

  func windowDidResignKey(_ notification: Notification) {
    Paster.shared.hide()
  }

  // 明确允许成为关键窗口
  override var canBecomeKey: Bool { true }

  init(windowFrame: NSRect) {
    super.init(contentRect: windowFrame, styleMask: [.borderless, .utilityWindow], backing: .buffered, defer: false)

    // 设置窗口样式
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .popUpMenu
    hidesOnDeactivate = true

    isReleasedWhenClosed = false
    delegate = self
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
  }

  func prepare(frame: NSRect) {
    if self.frame != frame { setFrame(frame, display: false) }
    let content = PasterView(screenWidth: frame.width).frame(width: frame.width, height: frame.height)
    contentView = PopupMenuSurface.make(content: content, size: frame.size, cornerRadius: 16)
  }
}
