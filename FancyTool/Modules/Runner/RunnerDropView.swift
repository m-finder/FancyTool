//
//  RunnerDropView.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/7/1.
//

import SwiftUI

struct RunnerDropView: View {
  @StateObject private var catalog = RunnerCatalog.shared

  var body: some View {
    HStack(spacing: 8) {
      if catalog.isImporting {
        ProgressView().controlSize(.small)
      } else {
        Image(systemName: "plus.circle.fill").font(.title).foregroundColor(Color.gray)
      }
      Text(String(localized: "Drag and drop GIF here.")).font(.caption).foregroundColor(Color.gray)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .onDrop(
      of: [.fileURL],
      delegate: RunnerDropHandler { url in
        catalog.add(url: url)
      }
    )
    .alert(
      "Could not import GIF",
      isPresented: Binding(
        get: { catalog.importError != nil }, set: { if !$0 { catalog.importError = nil } }
      )
    ) {
      Button("OK") { catalog.importError = nil }
    } message: {
      Text(catalog.importError ?? "")
    }
  }
}
