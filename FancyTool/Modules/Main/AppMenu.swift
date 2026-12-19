import AppKit

@MainActor
final class AppMenu: NSObject {
  static let shared = AppMenu()

  let menu = NSMenu()
  private let state = AppState.shared
  private var features: [NSMenuItem: (key: ReferenceWritableKeyPath<AppState, Bool>, update: (Bool) -> Void)] = [:]
  private lazy var settingsWindow = AppWindow(
    title: String(localized: "Setting"),
    size: NSSize(width: 640, height: 400),
    minimumSize: NSSize(width: 600, height: 380),
    isResizable: true,
    hidesToolbar: true,
    contentView: SettingsView()
  )
  private lazy var aboutWindow = AppWindow(title: String(localized: "About"), contentView: AboutView())

  private override init() {
    super.init()
    if Hidder.isSupported {
      addFeature(String(localized: "Hidder"), \.showHidder) { enabled in
        if enabled { Hidder.shared.mount() } else { Hidder.shared.unmount() }
      }
    }
    addFeature(String(localized: "Texter"), \.showTexter) { enabled in
      if enabled { Texter.shared.mount() } else { Texter.shared.unmount() }
    }
    addFeature(String(localized: "Paster"), \.showPaster) { enabled in
      if enabled { Paster.shared.mount() } else { Paster.shared.unmount() }
    }
    addFeature(String(localized: "Rounder"), \.showRounder) { enabled in
      if enabled { Rounder.shared.mount() } else { Rounder.shared.unmount() }
    }
    addFeature(String(localized: "Monitor"), \.showMonitor) { [state] enabled in
      guard enabled else { return Monitor.shared.unmount() }
      if !state.showCPU && !state.showNetwork && !state.showStorage && !state.showBattery && !state.showMemory {
        state.showCPU = true
      }
      Monitor.shared.mount()
    }
    addFeature(String(localized: "Duo"), \.showDuo) { enabled in
      if enabled { Duo.shared.mount() } else { Duo.shared.unmount() }
    }
    addFeature(String(localized: "Shotter"), \.showShotter) { enabled in
      if enabled { Shotter.shared.mount() } else { Shotter.shared.unmount() }
    }
    menu.addItem(.separator())
    add(String(localized: "Setting"), action: #selector(showSettings), key: "s")
    add(String(localized: "About"), action: #selector(showAbout), key: "a")
    add(String(localized: "Check for Updates"), action: #selector(checkForUpdates), key: "r")
    add(String(localized: "Quit App"), action: #selector(quit), key: "q")
    refreshFeatureStates()
  }

  @discardableResult
  private func add(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
    let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
    item.target = self
    return item
  }

  private func addFeature(_ title: String, _ key: ReferenceWritableKeyPath<AppState, Bool>,
                          update: @escaping (Bool) -> Void) {
    let item = add(title, action: #selector(toggleFeature(_:)))
    features[item] = (key, update)
  }

  func refreshFeatureStates() {
    for (item, feature) in features {
      item.state = state[keyPath: feature.key] ? .on : .off
    }
  }

  @objc private func toggleFeature(_ sender: NSMenuItem) {
    guard let feature = features[sender] else { return }
    state[keyPath: feature.key].toggle()
    feature.update(state[keyPath: feature.key])
    refreshFeatureStates()
  }

  @objc private func showSettings() { settingsWindow.show() }
  @objc private func showAbout() { aboutWindow.show() }
  @objc private func quit() { NSApp.terminate(nil) }

  @objc private func checkForUpdates() {
    Task { await UpdateChecker.shared.checkManually() }
  }

  @objc func toggleHidder(_ sender: NSStatusBarButton) { Hidder.shared.toggle() }
  @objc func texterPopover(_ sender: NSStatusBarButton) { Texter.shared.togglePanel(sender) }
  @objc func monitorPopover(_ sender: NSStatusBarButton) { Monitor.shared.togglePanel(sender) }
  @objc func duoPopover(_ sender: NSStatusBarButton) { Duo.shared.togglePanel(sender) }
}
