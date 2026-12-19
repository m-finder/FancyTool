import AppKit
import SwiftUI
import Combine

@MainActor
final class Duo {
  static let shared = Duo()
  private var item: NSStatusItem?
  private var statusSubscription: AnyCancellable?
  private var statusSnapshot: DuoStatusSnapshot?
  private let statusImage = StatusItemImage()
  private var inputImages: [String: NSImage] = [:]
  private var panel: StatusItemPanel?

  func mount() {
    guard item == nil else { return }
    DuoMetrics.shared.start()
    DuoInputSources.shared.start()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.autosaveName = "FancyTool.Duo"
    self.item = item
    item.button?.target = AppMenu.shared
    item.button?.action = #selector(AppMenu.duoPopover(_:))
    item.button?.imagePosition = .imageOnly
    statusSubscription = DuoMetrics.shared.objectWillChange
      .merge(with: DuoInputSources.shared.objectWillChange)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.refreshStatusGlyph() }
    refreshStatusGlyph()
  }

  func unmount() {
    panel?.close(); panel = nil
    statusSubscription = nil
    statusSnapshot = nil
    statusImage.clear()
    inputImages.removeAll()
    if let item { NSStatusBar.system.removeStatusItem(item) }
    self.item = nil
    DuoMetrics.shared.stop()
    DuoInputSources.shared.stop()
  }

  func togglePanel(_ sender: NSStatusBarButton) {
    if panel?.isShown == true { panel?.close(); return }
    DuoBrightness.shared.refresh()
    let maximumHeight = sender.window?.screen.map { $0.visibleFrame.height - 22 } ?? 700
    let content = DuoPopover(maximumPanelHeight: maximumHeight) { [weak self] height in
      self?.panel?.setContentSize(NSSize(width: DuoPopover.panelSize.width, height: height))
    }
    if panel == nil { panel = StatusItemPanel(size: DuoPopover.panelSize, resizesContent: true) }
    panel?.show(relativeTo: sender, size: DuoPopover.panelSize, content: content, padding: 12)
  }

  func closePanel() { panel?.close() }

  func refreshStatusGlyph() {
    guard let button = item?.button else { return }
    let snapshot = DuoStatusSnapshot()
    guard statusSnapshot != snapshot else { return }
    let sameMetrics = statusSnapshot?.hasSameMetrics(as: snapshot) == true
    if !sameMetrics { inputImages.removeAll() }
    if !sameMetrics || statusSnapshot?.inputBadge != snapshot.inputBadge {
      guard let image = inputImages[snapshot.inputBadge] ?? statusImage.render(snapshot.glyph) else { return }
      inputImages[snapshot.inputBadge] = image
      if item?.length != image.size.width { item?.length = image.size.width }
      statusImage.update(image, on: button)
    }
    statusSnapshot = snapshot
    let description = snapshot.description
    guard button.toolTip != description else { return }
    button.toolTip = description
    button.setAccessibilityLabel(String(localized: "Quick Controls"))
    button.setAccessibilityValue(description)
  }
}

@MainActor
private struct DuoStatusSnapshot: Equatable {
  let battery: DuoBattery?
  let connected: Bool
  let volume: Double?
  let muted: Bool
  let inputBadge: String
  let inputName: String
  let glyphStyle: DuoStatusGlyphStyle

  init() {
    let metrics = DuoMetrics.shared
    battery = metrics.battery
    connected = metrics.wifiConnected
    volume = metrics.audio.volume
    muted = metrics.audio.muted
    inputBadge = DuoInputSources.shared.shortName
    inputName = DuoInputSources.shared.currentName
    glyphStyle = AppState.shared.duoStatusGlyphStyle
  }

  var glyph: some View {
    DuoStatusGlyph(batteryLevel: battery.map { Double($0.percentage) / 100 },
                   charging: battery?.charging == true, pluggedIn: battery?.pluggedIn == true,
                   connected: connected, volume: volume, muted: muted, inputBadge: inputBadge, style: glyphStyle)
  }

  func hasSameMetrics(as other: Self) -> Bool {
    battery?.percentage == other.battery?.percentage && battery?.charging == other.battery?.charging
      && battery?.pluggedIn == other.battery?.pluggedIn && connected == other.connected
      && glyphStyle == other.glyphStyle
      && DuoStatusGlyph.soundBars(volume, muted: muted) == DuoStatusGlyph.soundBars(other.volume, muted: other.muted)
  }

  var description: String {
    let battery = String(localized: "Battery") + ": " + (battery.map { PercentText.whole(Double($0.percentage)) } ?? "—")
      + (self.battery?.charging == true ? " (" + String(localized: "Charging") + ")" : "")
    let sound = String(localized: "Sound") + ": " + (muted
      ? String(localized: "Mute")
      : volume.map { PercentText.whole($0 * 100) } ?? "—")
    return [String(localized: "Duo"), battery, sound, inputName].joined(separator: " · ")
  }
}

enum DuoStatusGlyphStyle: String, CaseIterable {
  case compact, battery = "open"

  var title: LocalizedStringKey {
    switch self {
    case .compact: "Ring"
    case .battery: "Battery"
    }
  }
}

struct DuoStatusGlyph: View {
  @Environment(\.colorScheme) private var scheme
  let batteryLevel: Double?
  let charging: Bool
  var pluggedIn = false
  let connected: Bool
  let volume: Double?
  let muted: Bool
  let inputBadge: String
  var style: DuoStatusGlyphStyle = .compact
  var normalBatteryColor: Color = .yellow

  private var charge: Double? {
    batteryLevel.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil }
  }

  private var showsPower: Bool { charging || pluggedIn }

  private var batteryColor: Color {
    guard let charge else { return .secondary }
    if showsPower {
      return scheme == .dark ? .green : Color(red: 0, green: 0.59, blue: 0.35)
    }
    if style == .battery && charge < 0.2 { return .red }
    return normalBatteryColor
  }

  var body: some View {
    ZStack {
      switch style {
      case .compact:
        compactGauge
        ringArcs([(-70, -52), (-36, -10), (6, 40)])
          .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
          .opacity(connected ? 1 : 0.3)
        badge(size: 7.5, width: 10).position(x: 13, y: 9.5)
        soundWave.position(x: 13, y: 18)
      case .battery:
        batteryGauge
        UnevenRoundedRectangle(bottomTrailingRadius: 1.5, topTrailingRadius: 1.5)
          .fill(batteryColor).frame(width: 1.5, height: 4).position(x: 27.25, y: 11)
      }
    }
    .foregroundStyle(.primary)
    .frame(width: style == .compact ? 26 : 28, height: 22)
    .fixedSize()
    .accessibilityHidden(true)
  }

  private func badge(size: CGFloat, width: CGFloat) -> some View {
    Text(inputBadge).font(.system(size: size, weight: style == .compact ? .semibold : .bold, design: .rounded))
      .lineLimit(1).minimumScaleFactor(0.65).frame(width: width)
  }

  private var compactArc: Path {
    ringArcs(showsPower ? [(140, 153), (223, 250)] : [(140, 250)])
  }

  private func ringArcs(_ segments: [(Double, Double)]) -> Path {
    Path { path in
      for (start, end) in segments {
        let angle = Angle.degrees(start)
        path.move(to: CGPoint(x: 13 + 9.1 * cos(angle.radians), y: 10.6 + 9.1 * sin(angle.radians)))
        path.addArc(center: CGPoint(x: 13, y: 10.6), radius: 9.1,
                    startAngle: angle, endAngle: .degrees(end), clockwise: false)
      }
    }
  }

  private var batteryGauge: some View {
    let width: CGFloat = 25
    let powerPosition = CGPoint(x: 13, y: 18)
    return ZStack {
      HStack(spacing: 0) {
        batteryColor.opacity(0.95).frame(width: width * (charge ?? 0))
        Color.primary.opacity(scheme == .dark ? 0.55 : 0.4)
      }
      .frame(width: width, height: 13)
      .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .circular))
      .position(x: 13, y: 11)
      ZStack {
        Image(systemName: connected ? "wifi" : "wifi.slash")
          .font(.system(size: 5.5, weight: .bold))
          .opacity(connected ? 1 : 0.5).position(x: 19, y: 8)
        badge(size: 7.5, width: 9).position(x: 7, y: 10.5)
        soundWave.scaleEffect(0.7).position(x: 19, y: 14)
        if showsPower {
          Circle().frame(width: 7, height: 7).position(powerPosition)
        }
      }
      .foregroundStyle(.white)
      .compositingGroup()
      .blendMode(.destinationOut)
      if showsPower {
        powerSymbol(size: 4.75)
          .transformEffect(charging ? CGAffineTransform(translationX: -0.25, y: 0.25) : .identity)
          .position(powerPosition)
      }
    }
    .compositingGroup()
  }

  private func powerSymbol(size: CGFloat) -> some View {
    Image(systemName: charging ? "bolt.fill" : "powerplug.fill")
      .font(.system(size: size, weight: .semibold)).foregroundStyle(batteryColor)
      .rotationEffect(.degrees(charging ? 0 : -90))
  }

  private var compactGauge: some View {
    let path = compactArc
    let stroke = StrokeStyle(lineWidth: 1.5, lineCap: .round)
    return ZStack {
      path.stroke(style: stroke).opacity(0.23)
      if charge != 0 {
        path.trimmedPath(from: 0, to: charge ?? 1).stroke(batteryColor, style: stroke)
      }
      if showsPower {
        powerSymbol(size: 6).position(x: 4, y: 9.5)
      }
    }
    .foregroundStyle(batteryColor)
    .compositingGroup()
  }

  static func soundBars(_ volume: Double?, muted: Bool) -> Int? {
    guard !muted, volume != 0 else { return nil }
    guard let volume, volume.isFinite, volume > 0 else { return 0 }
    return volume < 0.33 ? 1 : (volume < 0.67 ? 2 : 3)
  }

  @ViewBuilder private var soundWave: some View {
    DuoSoundWaveform(filledBars: Self.soundBars(volume, muted: muted).map {
      switch $0 {
      case 0: 0
      case 1: 1
      case 2: 3
      default: 5
      }
    } ?? 0, muted: muted || volume == 0)
  }
}

private struct DuoSoundWaveform: View {
  let filledBars: Int
  let muted: Bool

  var body: some View {
    Canvas { context, size in
      for index in 0..<5 {
        let filled = filledBars > 0 && abs(index - 2) <= filledBars / 2
        let height = [2.0, 3.3, 4.6, 3.3, 2.0][index]
        let rect = CGRect(x: Double(index) * 2.2, y: (size.height - height) / 2, width: 1.4, height: height)
        if filled {
          context.fill(Path(roundedRect: rect, cornerRadius: 0.7), with: .foreground)
        } else {
          context.stroke(Path(roundedRect: rect.insetBy(dx: 0.2, dy: 0.2), cornerRadius: 0.5),
                         with: .foreground, lineWidth: 0.4)
        }
      }
      if muted {
        var slash = Path()
        slash.move(to: CGPoint(x: 1.6, y: 5.8))
        slash.addLine(to: CGPoint(x: 8.6, y: 0.4))
        context.blendMode = .destinationOut
        context.stroke(slash, with: .color(.white), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        context.blendMode = .normal
        context.stroke(slash, with: .foreground, style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
      }
    }
    .frame(width: 10.2, height: 6.2)
  }
}
