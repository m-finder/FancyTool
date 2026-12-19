import SwiftUI
import AppKit
import Combine
import SystemInfoKit

@MainActor
final class Monitor {
  static let shared = Monitor()

  private var panel: StatusItemPanel?
  private var item: NSStatusItem?
  private var statusSubscriptions = Set<AnyCancellable>()
  private var statusSelection: MonitorSelection?
  private var statusReadings: MonitorReadings?
  private let statusImage = StatusItemImage()

  func mount() {
    guard item == nil else { return }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.autosaveName = "FancyTool.Monitor"
    self.item = item
    item.button?.target = AppMenu.shared
    item.button?.action = #selector(AppMenu.monitorPopover(_:))
    item.button?.imagePosition = .imageOnly
    item.button?.setAccessibilityLabel(String(localized: "Monitor"))
    AppState.shared.objectWillChange.receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.refreshStatus(MonitorMetrics.shared.bundle) }
      .store(in: &statusSubscriptions)
    MonitorMetrics.shared.$bundle.sink { [weak self] bundle in
      self?.refreshStatus(bundle)
    }.store(in: &statusSubscriptions)
  }

  func unmount() {
    panel?.close()
    panel = nil
    MonitorMetrics.shared.setMonitorPanelVisible(false)
    statusSubscriptions.removeAll()
    statusSelection = nil
    statusReadings = nil
    statusImage.clear()
    if let item { NSStatusBar.system.removeStatusItem(item) }
    item = nil
  }

  func togglePanel(_ sender: NSStatusBarButton) {
    if panel?.isShown == true {
      panel?.close()
      return
    }
    guard sender.window?.screen != nil else { return }
    if panel == nil {
      panel = StatusItemPanel(size: MonitorPopover.panelSize)
      panel?.onClose = { MonitorMetrics.shared.setMonitorPanelVisible(false) }
    }
    MonitorMetrics.shared.setMonitorPanelVisible(true)
    panel?.show(relativeTo: sender, size: MonitorPopover.panelSize, content: MonitorPopover())
  }

  private func refreshStatus(_ bundle: SystemInfoBundle?) {
    guard let item, let button = item.button else { return }
    let selection = MonitorSelection()
    let readings = selection.readings(bundle, previous: statusSelection == selection ? statusReadings : nil)
    guard statusSelection != selection || statusReadings != readings else { return }
    if statusSelection != selection
      || statusReadings?.hasSameDisplay(as: readings) != true {
      let content = MonitorStatusView(state: selection, readings: readings)
        .frame(height: MonitorLayout.height)
        .padding(.horizontal, MonitorLayout.horizontalPadding)
      guard let image = statusImage.render(content, template: selection.layout.hasMetrics) else { return }
      if item.length != selection.layout.size.width { item.length = selection.layout.size.width }
      statusImage.update(image, on: button)
    }
    statusSelection = selection
    statusReadings = readings
    var values: [String] = []
    for (enabled, name, value) in [
      (selection.showCPU, String(localized: "CPU"), readings.cpu),
      (selection.showMemory, String(localized: "Memory"), readings.memory),
      (selection.showStorage, String(localized: "Storage"), readings.storage),
      (selection.showBattery, String(localized: "Battery"), readings.battery)
    ] where enabled {
      values.append(name + ": " + PercentText.oneDecimal(value))
    }
    if selection.showNetwork {
      values.append(readings.networkDescription)
    }
    let description = values.joined(separator: " · ")
    guard button.toolTip != description else { return }
    button.toolTip = description
    button.setAccessibilityValue(description)
  }
}

private struct MonitorStatusView: View {
  let state: MonitorSelection
  let readings: MonitorReadings

  var body: some View {
    if state.layout.hasMetrics {
      MonitorView(state: state, readings: readings)
    } else {
      Image(RunnerConfig.defaultIconName)
        .resizable()
        .interpolation(.none)
        .scaledToFit()
        .frame(width: 25, height: 25)
        .frame(width: MonitorLayout.emptyWidth,
               height: MonitorLayout.height, alignment: .center)
        .clipped()
    }
  }
}
