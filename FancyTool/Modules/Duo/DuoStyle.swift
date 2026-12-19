import SwiftUI

struct DuoWirelessIcon: View {
  enum Kind { case wifi, bluetooth }
  let kind: Kind
  let powered: Bool?

  var body: some View {
    Group {
      switch kind {
      case .wifi:
        Image(systemName: powered == false ? "wifi.slash" : "wifi")
          .font(.system(size: 10.5, weight: .semibold))
      case .bluetooth:
        DuoBluetoothMark()
          .stroke(style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))
          .frame(width: 6, height: 11.5)
      }
    }
    .foregroundStyle(powered == true ? Color.white : .secondary)
    .frame(width: 20, height: 20)
    .background {
      Circle().fill(powered == true ? Color.accentColor.gradient : Color.primary.opacity(0.08).gradient)
    }
    .frame(width: 19, height: 22)
    .accessibilityHidden(true)
  }
}

private struct DuoBluetoothMark: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.midY - rect.width / 2))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY + rect.width / 2))
    path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY - rect.width / 2))
    path.addLine(to: CGPoint(x: rect.minX, y: rect.midY + rect.width / 2))
    return path
  }
}

struct DuoStyle: ViewModifier {
  @Environment(\.colorScheme) private var scheme

  func body(content: Content) -> some View {
    content
      .background {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
          .fill(scheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.5))
      }
      .overlay {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
          .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.07 : 0.055), lineWidth: 0.5)
          .allowsHitTesting(false)
      }
  }
}

/// Keeps native slider keyboard, mouse and accessibility behavior while drawing
/// a compact filled track. The control's frame does not depend on its value.
struct DuoLevelSlider: NSViewRepresentable {
  @Binding var value: Double
  let tint: Color
  let enabled: Bool
  let label: String
  var alignsKnobToTrack = false

  func makeNSView(context: Context) -> NSSlider {
    let slider = NSSlider()
    slider.cell = DuoSliderCell()
    slider.target = context.coordinator
    slider.action = #selector(Coordinator.changed(_:))
    slider.minValue = 0
    slider.maxValue = 1
    slider.isContinuous = true
    slider.focusRingType = .none
    return slider
  }

  func updateNSView(_ slider: NSSlider, context: Context) {
    context.coordinator.value = $value
    slider.doubleValue = value.isFinite ? min(1, max(0, value)) : 0
    slider.isEnabled = enabled
    slider.setAccessibilityLabel(label)
    if let cell = slider.cell as? DuoSliderCell {
      cell.tint = NSColor(tint)
      cell.alignsKnobToTrack = alignsKnobToTrack
    }
    slider.needsDisplay = true
  }

  func makeCoordinator() -> Coordinator { Coordinator(value: $value) }

  @MainActor
  final class Coordinator: NSObject {
    var value: Binding<Double>
    init(value: Binding<Double>) { self.value = value }
    @objc func changed(_ sender: NSSlider) { value.wrappedValue = sender.doubleValue }
  }
}

private final class DuoSliderCell: NSSliderCell {
  private let knobDiameter: CGFloat = 10
  var tint = NSColor.controlAccentColor
  var alignsKnobToTrack = false

  override func knobRect(flipped: Bool) -> NSRect {
    var rect = super.knobRect(flipped: flipped)
    guard alignsKnobToTrack else { return rect }
    let bar = barRect(flipped: flipped)
    rect.size.width = knobDiameter
    rect.origin.x = bar.minX + max(0, bar.width - knobDiameter) * doubleValue
    return rect
  }

  override func drawBar(inside rect: NSRect, flipped: Bool) {
    let track = NSRect(x: rect.minX, y: rect.midY - 3, width: rect.width, height: 6)
    NSColor.labelColor.withAlphaComponent(isEnabled ? 0.09 : 0.04).setFill()
    NSBezierPath(roundedRect: track, xRadius: 3, yRadius: 3).fill()
    let fillWidth = doubleValue <= minValue ? 0 : doubleValue >= maxValue ? track.width
      : min(track.width, max(0, knobRect(flipped: flipped).midX - track.minX))
    let fill = NSRect(x: track.minX, y: track.minY, width: fillWidth, height: track.height)
    if fill.width > 0 {
      tint.withAlphaComponent(isEnabled ? 0.85 : 0.18).setFill()
      NSBezierPath(roundedRect: fill, xRadius: 3, yRadius: 3).fill()
    }
  }
  override func drawKnob(_ rect: NSRect) {
    guard isEnabled else { return }
    let knob = rect.insetBy(dx: (rect.width - knobDiameter) / 2, dy: (rect.height - knobDiameter) / 2)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
    shadow.shadowBlurRadius = 2
    shadow.shadowOffset = NSSize(width: 0, height: -0.5)
    shadow.set()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: knob).fill()
    NSGraphicsContext.restoreGraphicsState()
    tint.withAlphaComponent(0.25).setStroke()
    let border = NSBezierPath(ovalIn: knob.insetBy(dx: 0.25, dy: 0.25))
    border.lineWidth = 0.5
    border.stroke()
  }
}
