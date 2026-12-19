//
//  HidderSettings.swift
//  FancyTool
//
//  Created by 吴雲放 on 2026/7/24.
//

import Combine
import SwiftUI

struct HidderSettings: View {
  @ObservedObject private var state = AppState.shared
  @State private var hidderSizeDebouncer: AnyCancellable?

  var body: some View {
    SettingsForm {
      SettingsFormRow("Hidder size:") {
        Slider(
          value: Binding(
            get: { Double(state.hidderSize) },
            set: { state.hidderSize = Int($0) }
          ),
          in: 5...10,
          step: 1
        ).frame(width: 150)

        Text(verbatim: "\(state.hidderSize)").frame(width: 24, alignment: .trailing)
      }
      .onChange(of: state.hidderSize) { _, newValue in
        hidderSizeDebouncer?.cancel()
        hidderSizeDebouncer = Just(newValue)
          .delay(for: .milliseconds(50), scheduler: RunLoop.main)
          .sink { _ in Hidder.shared.refresh() }
      }
    }
  }
}

#Preview {
  HidderSettings()
}
