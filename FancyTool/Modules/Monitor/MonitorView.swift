//
//  MonitorView.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/10/30.
//

import SwiftUI
import SystemInfoKit

struct MonitorView: View {
  let state: MonitorSelection
  let readings: MonitorReadings

  private func icon(_ name: String, size: CGSize) -> some View {
    Image(nsImage: MonitorStatusSymbols.image(named: name))
      .resizable()
      .scaledToFit()
      .frame(width: size.width, height: size.height)
      .fixedSize()
  }

  private struct Metric: Identifiable {
    let id: String
    let symbol: String
    let value: Double?
  }

  private var enabledMetrics: [Metric] {
    var result: [Metric] = []
    if state.showCPU { result.append(Metric(id: String(localized: "CPU"), symbol: "cpu", value: readings.cpu)) }
    if state.showMemory { result.append(Metric(id: String(localized: "Memory"), symbol: "memorychip", value: readings.memory)) }
    if state.showStorage { result.append(Metric(id: String(localized: "Storage"), symbol: "internaldrive", value: readings.storage)) }
    if state.showBattery { result.append(Metric(id: String(localized: "Battery"), symbol: readings.batterySymbol, value: readings.battery)) }
    return result
  }

  var body: some View {
    let values = enabledMetrics
    let layout = state.layout
    HStack(spacing: layout.spacing) {
      if layout.pairsMetrics {
        ForEach(0..<((values.count + 1) / 2), id: \.self) { column in
          let index = column * 2
          if index + 1 < values.count {
            VStack(spacing: 0) {
              metricRow(values[index], layout: layout)
              metricRow(values[index + 1], layout: layout)
            }.frame(width: layout.metricWidth, height: MonitorLayout.height)
          } else {
            standaloneMetric(values[index], layout: layout)
          }
        }
      } else {
        ForEach(values) { metricRow($0, layout: layout) }
      }
      if state.showNetwork {
        if layout.isNetworkOnly {
          HStack(spacing: 1) {
            icon("arrow.up.arrow.down", size: CGSize(width: 10, height: 8))
            VStack(alignment: .trailing, spacing: -1) {
              Text(readings.upload.text).frame(width: 40)
              Text(readings.download.text).frame(width: 40)
            }
            .font(.system(size: 8))
            .monospacedDigit()
            .lineLimit(1)
          }
          .frame(width: layout.networkWidth, height: MonitorLayout.height)
          .help(Text(verbatim: readings.networkDescription))
        } else {
          // Leading-aligned values stay beside the arrows at every digit count.
          // Fixed slots and a separate inset preserve the gap from other metrics.
          Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
            networkRow(readings.upload.text, arrow: "arrow.up", layout: layout)
            networkRow(readings.download.text, arrow: "arrow.down", layout: layout)
          }
          .padding(.leading, layout.networkLeadingPadding)
          .frame(width: layout.networkWidth, height: MonitorLayout.height, alignment: .leading)
          .help(Text(verbatim: readings.networkDescription))
        }
      }
    }
    .frame(
      width: layout.contentWidth,
      height: MonitorLayout.height,
      alignment: .leading
    )
    .fixedSize()
  }

  private func metricRow(_ metric: Metric, layout: MonitorLayout) -> some View {
    HStack(spacing: layout.metricInnerSpacing) {
      icon(metric.symbol, size: layout.metricIconSize)
      metricValue(metric, size: layout.metricFontSize)
        .frame(width: layout.metricValueWidth, alignment: .trailing)
    }
    .frame(width: layout.metricWidth, height: layout.pairsMetrics ? layout.stackedRowHeight : MonitorLayout.height)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(metric.id))
    .accessibilityValue(Text(PercentText.oneDecimal(metric.value)))
    .help(metric.id)
  }

  private func standaloneMetric(_ metric: Metric, layout: MonitorLayout) -> some View {
    VStack(spacing: 0) {
      icon(metric.symbol, size: layout.metricIconSize)
        .frame(height: layout.stackedRowHeight)
      metricValue(metric, size: layout.metricFontSize).frame(height: layout.stackedRowHeight)
    }
    .frame(width: layout.standaloneWidth, height: MonitorLayout.height)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(metric.id))
    .accessibilityValue(Text(PercentText.oneDecimal(metric.value)))
    .help(metric.id)
  }

  private func metricValue(_ metric: Metric, size: CGFloat) -> some View {
    Text(PercentText.whole(metric.value.map { min(100, max(0, $0)) }))
      .font(.system(size: size, weight: .medium))
      .monospacedDigit()
      .lineLimit(1)
      .fixedSize()
  }

  private func networkRow(_ text: String, arrow: String, layout: MonitorLayout) -> some View {
    GridRow {
      icon(arrow, size: layout.networkArrowSize)
        .frame(width: layout.networkArrowWidth, height: layout.stackedRowHeight)
      Text(text)
        .font(.system(size: layout.networkFontSize, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .frame(width: layout.networkValueWidth, height: layout.stackedRowHeight,
               alignment: .leading)
    }
  }
}

@MainActor
private enum MonitorStatusSymbols {
  static var images: [String: NSImage] = [:]

  static func image(named name: String) -> NSImage {
    if let image = images[name] { return image }
    let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
    let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
      .withSymbolConfiguration(configuration) ?? NSImage()
    image.isTemplate = true
    images[name] = image
    return image
  }
}

struct MonitorSelection: Equatable {
  let showCPU: Bool
  let showMemory: Bool
  let showStorage: Bool
  let showBattery: Bool
  let showNetwork: Bool
  let compact: Bool

  @MainActor
  init(_ state: AppState = .shared) {
    showCPU = state.showCPU
    showMemory = state.showMemory
    showStorage = state.showStorage
    showBattery = state.showBattery
    showNetwork = state.showNetwork
    compact = state.monitorCompactLayout
  }

  var layout: MonitorLayout {
    MonitorLayout(metricCount: [showCPU, showMemory, showStorage, showBattery].filter { $0 }.count,
                  showsNetwork: showNetwork, compact: compact)
  }

  @MainActor
  func readings(_ bundle: SystemInfoBundle?, previous: MonitorReadings? = nil) -> MonitorReadings {
    MonitorReadings(bundle, cpu: showCPU, memory: showMemory, storage: showStorage,
                    battery: showBattery, network: showNetwork, previous: previous)
  }
}

#Preview {
  MonitorView(state: MonitorSelection(), readings: MonitorSelection().readings(nil))
}
