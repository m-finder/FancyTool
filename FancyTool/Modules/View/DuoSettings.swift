import SwiftUI

struct DuoSettings: View {
  @ObservedObject private var state = AppState.shared

  var body: some View {
    SettingsForm {
      SettingsFormRow("Icon Style") {
        HStack(spacing: 8) {
          ForEach(DuoStatusGlyphStyle.allCases, id: \.self) { style in
            styleButton(style)
          }
        }
      }
    }
  }

  private func styleButton(_ style: DuoStatusGlyphStyle) -> some View {
    let selected = state.duoStatusGlyphStyle == style
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    return Button {
      state.duoStatusGlyphStyle = style
      Duo.shared.refreshStatusGlyph()
    } label: {
      DuoStatusGlyph(
        batteryLevel: 0.8, charging: false, connected: true,
        volume: 0.6, muted: false, inputBadge: "A", style: style, normalBatteryColor: .green
      )
      .frame(maxWidth: .infinity, minHeight: 60)
      .background(selected ? Color.accentColor.opacity(0.09) : Color.primary.opacity(0.035), in: shape)
      .overlay(
        shape.strokeBorder(selected ? Color.accentColor : .primary.opacity(0.1), lineWidth: selected ? 1.5 : 0.5)
      )
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(style.title)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
