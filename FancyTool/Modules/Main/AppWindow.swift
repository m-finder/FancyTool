//
//  AppWindow.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/7/1.
//

import SwiftUI

@MainActor
final class AppWindow {
  private let window: NSWindow
  private let hidesToolbar: Bool

  init(
    title: String,
    size: NSSize = NSSize(width: 440, height: 400),
    minimumSize: NSSize? = nil,
    isResizable: Bool = false,
    hidesToolbar: Bool = false,
    contentView: some View
  ) {
    self.hidesToolbar = hidesToolbar
    var styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
    if isResizable { styleMask.insert(.resizable) }

    window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: styleMask,
      backing: .buffered,
      defer: false
    )
    window.center()
    window.title = title
    window.isReleasedWhenClosed = false
    let hostingView = NSHostingView(rootView: contentView.frame(maxWidth: .infinity))
    if isResizable { hostingView.sizingOptions = [] }
    window.contentView = hostingView
    window.minSize = minimumSize ?? size
  }

  func show() {
    if hidesToolbar { window.toolbar = nil }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    if hidesToolbar {
      DispatchQueue.main.async { [weak self] in
        self?.window.toolbar = nil
      }
    }
  }
}
