//
//  RunnerRemoveButton.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/7/1.
//

import SwiftUI

struct RunnerRemoveButton: View {
  let id: UUID

  var body: some View {
    Button {
      DispatchQueue.main.async { RunnerCatalog.shared.remove(id: id) }
    } label: {
      Image(systemName: "xmark.circle.fill")
        .font(.system(size: 11))
        .foregroundColor(.red)
        .background(Color.white.opacity(0.8))
        .clipShape(Circle())
    }
    .buttonStyle(.plain)
    .zIndex(1)
    .frame(width: 16, height: 16)
    .contentShape(Circle())
  }
}
