//
//  Paster.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/7/19.
//

import AppKit
import SwiftUI
import Foundation
import Combine
import KeyboardShortcuts

@MainActor
final class Paster: ObservableObject {
  static let shared = Paster()

  private let store = PasterStore()
  private var capturePending = false
  private var captureQueued = false
  private var isMounted = false
  private var shortcutRegistered = false
  private var systemSleeping = false
  private var displaySleeping = false
  private var sleepObservers = Set<AnyCancellable>()
  private var pasteTask: Task<Void, Never>?
  private var changeCount: Int

  private let state = AppState.shared
  @Published private(set) var history: [PasterModel] = []

  private(set) var window: PasterWindow?
  private let pasteboard = NSPasteboard.general
  private var targetApp: NSRunningApplication?

  private init() {
    changeCount = pasteboard.changeCount
    trimToLimit()
  }

  // MARK: - 挂载
  func mount() {
    guard !isMounted else { return }
    isMounted = true
    observeSleep()
    startObserving()

    // The shortcut package appends handlers; register once across enable cycles.
    if !shortcutRegistered {
      shortcutRegistered = true
      KeyboardShortcuts.onKeyUp(for: .paster) { [weak self] in
        DispatchQueue.main.async {
          guard let self, self.isMounted else { return }
          self.targetApp = NSWorkspace.shared.frontmostApplication
          if self.window?.isVisible == true { self.hide() } else { self.show() }
        }
      }
    }
    KeyboardShortcuts.enable(.paster)
  }

  private func startObserving() {
    guard isMounted, !systemSleeping, !displaySleeping else { return }
    ClipboardEvents.onHistoryChange = { [weak self] count in self?.captureClipboard(changeCount: count) }
  }

  private func stopObserving() {
    ClipboardEvents.onHistoryChange = nil
    captureQueued = false
  }

  private func observeSleep() {
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                 NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
      workspace.publisher(for: name)
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
          guard let self, self.isMounted else { return }
          switch name {
          case NSWorkspace.willSleepNotification: self.systemSleeping = true
          case NSWorkspace.didWakeNotification: self.systemSleeping = false
          case NSWorkspace.screensDidSleepNotification: self.displaySleeping = true
          default: self.displaySleeping = false
          }
          if self.systemSleeping || self.displaySleeping {
            self.stopObserving()
          } else {
            self.captureClipboard()
            self.startObserving()
          }
        }
        .store(in: &sleepObservers)
    }
  }

  // MARK: - 剪贴板监听
  private func captureClipboard(changeCount observedCount: Int? = nil) {
    guard isMounted, !systemSleeping, !displaySleeping else { return }
    let currentChangeCount = observedCount ?? pasteboard.changeCount
    guard currentChangeCount != changeCount else { return }
    guard !capturePending else {
      captureQueued = true
      return
    }
    let icon = NSWorkspace.shared.frontmostApplication?.bundleURL?.path ?? "Unknown"
    let capture: PasterStore.Capture
    if let text = pasteboard.string(forType: .string),
       !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      capture = .text(text)
    } else if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
      // Transfer encoded bytes; all decoding and PNG/thumbnail work stays off the UI thread.
      capture = .image(data)
    } else { return }
    changeCount = currentChangeCount
    capturePending = true
    store.capture(capture, icon: icon, limit: state.historyCount) { [weak self] result in
      guard let self else { return }
      self.capturePending = false
      self.receive(result)
      if self.captureQueued {
        self.captureQueued = false
        self.captureClipboard()
      }
    }
  }

  // MARK: - 取消挂载
  func unmount() {
    isMounted = false
    stopObserving()
    sleepObservers.removeAll()
    systemSleeping = false
    displaySleeping = false
    pasteTask?.cancel()
    pasteTask = nil
    KeyboardShortcuts.disable(.paster)
    hide()
    window?.close()
    window = nil
    store.clearCache()
    targetApp = nil
  }

  // MARK: - 显示窗口
  private func show() {
    pasteTask?.cancel()
    pasteTask = nil
    guard window?.isVisible != true else { return }
    ClipboardEvents.checkNow()
    let mouse = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
    let frame = NSRect(origin: screen.frame.origin, size: NSSize(width: screen.frame.width, height: 360))
    if window == nil { window = PasterWindow(windowFrame: frame) }
    window?.prepare(frame: frame)

    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
    window?.orderFrontRegardless()
  }

  // MARK: - 隐藏窗口
  func hide() {
    guard let window, window.contentView != nil else { return }
    window.dismiss()
  }

  // MARK: - 删除数据
  func remove(_ record: PasterModel) {
    store.remove(id: record.id, limit: state.historyCount) { [weak self] in self?.receive($0) }
  }

  // MARK: - 选中数据
  func tap(_ item: PasterModel) {
    let application = targetApp
    pasteTask?.cancel()
    pasteTask = Task { @MainActor [weak self] in
      guard let self, await self.copyToClipboard(item), !Task.isCancelled else { return }
      self.hide()
      guard let application else { return }
      do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
      if self.state.autoPaste {
        await self.simulatePaste(to: application)
      } else {
        application.activate(options: [.activateAllWindows])
      }
    }
  }

  // MARK: - 复制到剪切板
  private func copyToClipboard(_ item: PasterModel) async -> Bool {
    let image: Data?
    if let name = item.imageFileName { image = await store.media(named: name) }
    else { image = nil }
    guard !Task.isCancelled else { return false }
    guard item.content != nil || image != nil else { return false }
    pasteboard.clearContents()
    let success: Bool
    if let text = item.content {
      success = pasteboard.setString(text, forType: .string)
    } else if let image {
      success = pasteboard.setData(image, forType: .png)
    } else { return false }
    if success {
      changeCount = pasteboard.changeCount
      ClipboardEvents.checkNow()
    }
    return success
  }

  func thumbnail(for item: PasterModel) async -> Data? {
    guard let name = item.thumbnailFileName else { return nil }
    return await store.media(named: name)
  }

  // MARK: - 模拟粘贴
  private func simulatePaste(to application: NSRunningApplication) async {
    guard !Task.isCancelled, requestAccessibilityPermission() else { return }

    guard let source = CGEventSource(stateID: .hidSystemState) else {
      return
    }

    application.activate(options: [.activateAllWindows])
    do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
    guard !Task.isCancelled else { return }
    // 模拟完整的 Command+V 粘贴操作
    let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: 0x37, keyDown: true)
    let vKeyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true)
    let vKeyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
    let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: 0x37, keyDown: false)

    cmdDown?.flags = .maskCommand
    vKeyDown?.flags = .maskCommand

    // 设置事件目标进程
    let pid = application.processIdentifier
    cmdDown?.postToPid(pid)
    usleep(1000)
    vKeyDown?.postToPid(pid)
    vKeyUp?.postToPid(pid)
    cmdUp?.postToPid(pid)
  }

  // MARK: - 辅助功能权限申请
  func requestAccessibilityPermission() -> Bool {
    if AXIsProcessTrusted() { return true }
    return AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
  }

  // MARK: - 持久化
  func togglePin(_ record: PasterModel) {
    store.togglePin(id: record.id, limit: state.historyCount) { [weak self] in self?.receive($0) }
  }

  func trimToLimit() {
    store.load(limit: state.historyCount) { [weak self] in self?.receive($0) }
  }

  private func receive(_ result: Result<[PasterModel], Error>) {
    switch result {
    case .success(let records):
      if history != records { history = records }
    case .failure(let error): print("Failed to update paste history: \(error)")
    }
  }
}
