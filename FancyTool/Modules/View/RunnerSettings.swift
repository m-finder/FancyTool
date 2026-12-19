//
//  RunnerSettings.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/7/25.
//

import SwiftUI

struct RunnerSettings: View {
  @ObservedObject private var state = AppState.shared
  @StateObject private var catalog = RunnerCatalog.shared

  private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 6)

  var body: some View {
    VStack(alignment: .center, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 8) {
            Toggle("Status pup", isOn: state.$runnerCompanion)
              .toggleStyle(.switch)
              .fixedSize()
              .onChange(of: state.runnerCompanion) { Runner.shared.change() }

            Divider().frame(height: 38)

            HStack(spacing: 4) {
              ForEach([RunnerState.running, .eating, .lowBattery], id: \.self) { mood in
                VStack(spacing: 1) {
                  if let image = RunnerArt.frame(
                    state: mood,
                    index: RunnerArt.previewIndex(for: mood),
                    scale: 3
                  ) {
                    Image(decorative: image, scale: 3)
                      .resizable()
                      .interpolation(.high)
                      .scaledToFit()
                      .frame(width: 30, height: 24)
                  }
                  Text(mood.title)
                    .font(.system(size: 9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity)
                .help(mood.title)
              }
            }
          }

          RunnerDropView()
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .modifier(RunnerCardSurface(colors: texterColors, isSelected: false))

          LazyVGrid(columns: columns, spacing: 5) {
            ForEach(catalog.cachedRunners) { runner in
              let isSelected = !state.runnerCompanion && state.runnerID == runner.id.uuidString
              RunnerPreview(runner: runner, isRunning: isSelected)
                .padding(3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) {
                  if !runner.isDefault {
                    RunnerRemoveButton(id: runner.id)
                  }
                }
                .modifier(
                  RunnerCardSurface(
                    colors: texterColors,
                    isSelected: isSelected
                  )
                )
                .contentShape(RoundedRectangle(cornerRadius: 5))
                .onTapGesture {
                  state.runnerCompanion = false
                  state.runnerID = isSelected ? "" : runner.id.uuidString
                  Runner.shared.change()
                }
                .id(runner.id.uuidString)
            }
          }
          .padding(.vertical, 10)
        }
        .padding(.horizontal, 10)
      }
      .contentMargins(.trailing, 18, for: .scrollContent)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .task { catalog.load() }
  }

  private var texterColors: [Color] {
    TexterPalette.colors(index: state.colorIndex, customData: state.customColorsData)
  }
}

private struct RunnerCardSurface: ViewModifier {
  let colors: [Color]
  let isSelected: Bool

  private var palette: [Color] { colors.isEmpty ? [.accentColor, .cyan] : colors }

  func body(content: Content) -> some View {
    let startColor = palette.first ?? .accentColor
    let endColor = palette.last ?? .cyan
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    content
      .clipShape(shape)
      .background {
        shape.fill(
          LinearGradient(
            colors: [
              startColor.opacity(isSelected ? 0.14 : 0.05),
              endColor.opacity(isSelected ? 0.08 : 0.025),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          ))
      }
      .overlay {
        shape.stroke(
          LinearGradient(
            colors: palette.map { $0.opacity(isSelected ? 0.92 : 0.52) },
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          ),
          lineWidth: isSelected ? 1.8 : 1
        )
      }
      .shadow(
        color: startColor.opacity(isSelected ? 0.34 : 0.12),
        radius: isSelected ? 8 : 3
      )
  }
}

#Preview {
  RunnerSettings()
}
