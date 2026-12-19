import AppKit
import SwiftUI

@MainActor
enum PopupMenuSurface {
  static func make(content: some View, size: NSSize, cornerRadius: CGFloat) -> NSView {
    let frame = NSRect(origin: .zero, size: size)
    let host = NSHostingView(rootView: content)
    host.sizingOptions = []
    host.frame = frame
    host.autoresizingMask = [.width, .height]

    if #available(macOS 26.0, *) {
      let glass = NSGlassEffectView(frame: frame)
      glass.style = .regular
      glass.cornerRadius = cornerRadius
      glass.contentView = host
      return glass
    }

    let surface = NSVisualEffectView(frame: frame)
    surface.material = .menu
    surface.blendingMode = .behindWindow
    surface.state = .active
    surface.maskImage = cornerMask(radius: cornerRadius)
    surface.wantsLayer = true
    surface.layer?.cornerRadius = cornerRadius
    surface.layer?.masksToBounds = true

    surface.addSubview(host)
    return surface
  }

  private static func cornerMask(radius: CGFloat) -> NSImage {
    let size = NSSize(width: radius * 2 + 1, height: radius * 2 + 1)
    let image = NSImage(size: size, flipped: false) { rect in
      NSColor.black.setFill()
      NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
      return true
    }
    image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    image.resizingMode = .stretch
    return image
  }
}
