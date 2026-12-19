//
//  MonitorSettings.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/7/25.
//

import SwiftUI

struct MonitorSettings: View {
  @ObservedObject private var state = AppState.shared

  var body: some View {
    SettingsForm {
      SettingsToggle("CPU", isOn: state.$showCPU)
      SettingsToggle("Network", isOn: state.$showNetwork)
      SettingsToggle("Storage", isOn: state.$showStorage)
      SettingsToggle("Memory", isOn: state.$showMemory)
      SettingsToggle("Battery", isOn: state.$showBattery)
      if MonitorSelection(state).layout.supportsCompactLayout {
        SettingsToggle("Compact Layout", isOn: state.$monitorCompactLayout)
          .help("Stack monitor modules to save menu-bar space. Turn off to arrange them horizontally.")
          .accessibilityIdentifier("monitor.compactLayout")
      }
    }
  }
}

#Preview {
  MonitorSettings()
}
