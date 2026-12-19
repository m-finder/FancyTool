//
//  PasterView.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/7/21.
//

import SwiftUI

@MainActor
struct PasterView: View {
  @ObservedObject private var paster = Paster.shared
  @State private var currentPage = 0
  @State private var searchText = ""
  @State private var filteredHistory: [PasterModel] = []
  @FocusState private var isSearching: Bool

  // 常量
  private enum Layout {
    static let pageSize = 5
    static let padding: CGFloat = 45
    static let spacing: CGFloat = 15
    static let height: CGFloat = 250
  }

  // 屏幕宽度
  let screenWidth: CGFloat

  // 可用内容宽度
  private var contentWidth: CGFloat {
    screenWidth - (Layout.padding * 2)
  }

  // 每个项目的宽度计算
  private var itemWidth: CGFloat {
    let totalSpacing = CGFloat(Layout.pageSize - 1) * Layout.spacing
    return (contentWidth - totalSpacing) / CGFloat(Layout.pageSize)
  }

  // 计算总页数
  private var pageCount: Int {
    (filteredHistory.count + Layout.pageSize - 1) / Layout.pageSize
  }

  private func refreshResults(_ history: [PasterModel]) {
    let query = PasterSearch.Query(searchText)
    filteredHistory =
      query.isEmpty
      ? history
      : history.filter {
        query.matches(content: $0.content, sourceAppPath: $0.icon)
      }
    currentPage = min(currentPage, max(0, pageCount - 1))
  }

  // MARK: - 取出当前页数据
  private func rows(_ page: Int) -> [PasterModel] {
    let records = filteredHistory
    return Array(records[PasterSearch.pageRange(page: page, count: records.count, pageSize: Layout.pageSize)])
  }

  // MARK: - 快捷键监听
  private func onAppear() {
    currentPage = 0
    isSearching = true
    guard let window = paster.window, window.keyMonitor == nil else { return }
    // 快捷键监听
    window.keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in

      // esc 键监听
      if event.keyCode == 53 {
        paster.hide()
        return nil
      }

      // tab 键监听
      if event.keyCode == 48, pageCount > 0 {
        let direction = event.modifierFlags.contains(.shift) ? -1 : 1
        currentPage = (currentPage + direction + pageCount) % pageCount
        return nil
      }

      if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "f" {
        isSearching = true
        return nil
      }

      // Command + 数字键处理 (1-5)
      if event.modifierFlags.contains(.command),
        let char = event.characters,
        let number = Int(char),
        (1...Layout.pageSize).contains(number)
      {
        let items = rows(currentPage)
        let index = number - 1

        // 确保当前页有足够的项目
        if index < items.count {
          paster.tap(items[index])
        }
        return nil
      }

      return event
    }
  }

  // MARK: - 空页面
  private func emptyView() -> some View {
    Text(
      paster.history.isEmpty
        ? String(localized: "No paste history available.")
        : String(localized: "No matching clipboard items.")
    )
    .foregroundStyle(.secondary)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  // MARK: - 内容页面
  private func contentView() -> some View {
    VStack(spacing: 10) {
      ScrollViewReader { proxy in

        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 0) {
            ForEach(0..<pageCount, id: \.self) { pageIndex in
              HStack(spacing: Layout.spacing) {
                // Pinning changes order; keep each card identified by its persistent ID.
                ForEach(Array(rows(pageIndex).enumerated()), id: \.element.id) { index, item in
                  PasterItem(
                    item: item,
                    shortcutNumber: index + 1
                  )
                  .frame(width: itemWidth, height: Layout.height)
                }
              }
              .frame(width: contentWidth)
              .id(pageIndex)
            }
          }
        }
        .onChange(of: currentPage) {
          withAnimation {
            proxy.scrollTo(currentPage, anchor: .leading)
          }
        }
        .onChange(of: searchText) {
          proxy.scrollTo(0, anchor: .leading)
        }
      }

      // 自定义分页指示器
      PageIndicator(total: pageCount, current: $currentPage)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Search text or app…", text: $searchText)
          .textFieldStyle(.plain)
          .focused($isSearching)
          .accessibilityLabel(String(localized: "Search text or app…"))
        if !searchText.isEmpty {
          Button {
            searchText = ""
            isSearching = true
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
          }
          .buttonStyle(.plain)
          .help(String(localized: "Clear search"))
        }
        Text(verbatim: "\(filteredHistory.count)")
          .monospacedDigit()
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .modifier(PasterToolbarSurface())

      if filteredHistory.isEmpty {
        emptyView()
      } else {
        contentView()
      }
    }
    .padding(.horizontal, Layout.padding)
    .padding(.vertical, 16)
    .onChange(of: searchText) {
      currentPage = 0
      refreshResults(paster.history)
    }
    .onReceive(paster.$history) { refreshResults($0) }
    .onAppear(perform: onAppear)
  }
}

private struct PasterToolbarSurface: ViewModifier {
  @ViewBuilder
  func body(content: Content) -> some View {
    if #available(macOS 26.0, *) {
      content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 8))
    } else {
      content.background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }
  }
}
