//
//  NSImage+Resize.swift
//  FancyTool
//
//  Created by 吴雲放 on 2026/8/19.
//

import AppKit

extension NSImage {
  func resized(to size: CGFloat) -> NSImage {
    let newImage = NSImage(size: NSSize(width: size, height: size))
    newImage.lockFocus()
    draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    newImage.unlockFocus()
    return newImage
  }
}
