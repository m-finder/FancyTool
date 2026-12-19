//
//  PasterItem.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/7/25.
//

import SwiftUI

@MainActor
struct PasterItem: View {
  let item: PasterModel
  let shortcutNumber: Int
  @ObservedObject private var state = AppState.shared
  @State private var isHovering = false
  @State private var thumbnail: NSImage?

  private var accentGradient: LinearGradient {
    LinearGradient(
      colors: ColorUtil.shared.getColor(index: state.colorIndex),
      startPoint: .topLeading, endPoint: .bottomTrailing)
  }

  var body: some View {
    VStack(spacing: 0) {
      PasterHeader(item: item)
        .background(accentGradient)

      VStack(alignment: .leading, spacing: 0) {
        if let textContent = item.content, !textContent.isEmpty {
          Text(textContent).lineSpacing(5).fontWeight(.light)
        }

        if let thumbnail {
          HStack {
            Spacer()
            Image(nsImage: thumbnail).resizable().scaledToFit()
            Spacer()
          }
          .padding(.vertical, 4)
        }
      }
      .padding(10)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

      DashedDivider()

      PasterFooter(number: shortcutNumber, item: item)
    }
    .background(Color(.controlBackgroundColor).opacity(0.2))
    .clipShape(RoundedRectangle(cornerRadius: 15))
    .overlay(
      RoundedRectangle(cornerRadius: 15).stroke(
        accentGradient,
        lineWidth: 2
      )
    )
    .overlay(
      RoundedRectangle(cornerRadius: 15).stroke(
        isHovering ? Color.blue : Color.clear,
        lineWidth: 2
      )
    )
    .onHover { isHovering = $0 }
    .onTapGesture {
      Paster.shared.tap(item)
    }
    .task(id: item.id) {
      guard let data = await Paster.shared.thumbnail(for: item), !Task.isCancelled else { return }
      thumbnail = NSImage(data: data)
    }
    .id(item.id)
  }
}
