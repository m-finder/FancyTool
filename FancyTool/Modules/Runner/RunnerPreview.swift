//
//  RunnerPreview.swift
//  FancyTool
//
//  Created by 吴雲放 on 2025/7/1.
//

import Combine
import SwiftUI

struct RunnerPreview: View {
  let runner: RunnerModel
  let isRunning: Bool

  @State private var frames: [CGImage] = []

  private struct FrameLoad: Equatable {
    let runnerID: UUID
    let isRunning: Bool
  }

  var body: some View {
    let load = FrameLoad(runnerID: runner.id, isRunning: isRunning)
    VStack {
      if let first = frames.first {
        if isRunning, frames.count > 1 {
          RunnerPreviewAnimation(frames: frames, sharp: runner.isDefault && !runner.isPowerStar)
            .aspectRatio(CGFloat(first.width) / CGFloat(first.height), contentMode: .fit)
            .accessibilityHidden(true)
        } else {
          Image(decorative: first, scale: 1)
            .interpolation(runner.isPowerStar ? .medium : runner.isDefault ? .none : .high)
            .resizable()
            .scaledToFit()
            .accessibilityLabel(Text(""))
        }
      } else {
        Image("default").resizable().scaledToFit()
      }
    }
    .task(id: load) {
      let previewIndex = runner.isDefault ? runner.frameNumber / 3 : 0
      let loadedFrames = await RunnerGIF.loadFrames(
        for: runner, height: RunnerGIF.displayHeight,
        firstIndex: isRunning ? 0 : previewIndex, count: isRunning ? runner.frameNumber : 1
      )
      guard !Task.isCancelled else { return }
      frames = loadedFrames
    }
  }
}

private struct RunnerPreviewAnimation: NSViewRepresentable {
  let frames: [CGImage]
  let sharp: Bool

  func makeNSView(context: Context) -> VisibilityView {
    VisibilityView()
  }

  func updateNSView(_ nsView: VisibilityView, context: Context) {
    nsView.configure(frames: frames, sharp: sharp)
  }

  static func dismantleNSView(_ nsView: VisibilityView, coordinator: ()) {
    nsView.stopObserving()
  }

  final class VisibilityView: NSView {
    private let imageLayer = CALayer()
    private var frames: [CGImage] = []
    private var observations = Set<AnyCancellable>()
    private var lastVisibility: Bool?

    override init(frame frameRect: NSRect) {
      super.init(frame: frameRect)
      wantsLayer = true
      imageLayer.contentsGravity = .resizeAspect
      layer?.addSublayer(imageLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
      super.layout()
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      imageLayer.frame = bounds
      CATransaction.commit()
    }

    func configure(frames: [CGImage], sharp: Bool) {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      defer { CATransaction.commit() }
      imageLayer.magnificationFilter = sharp ? .nearest : .linear
      imageLayer.minificationFilter = sharp ? .nearest : .trilinear
      guard !self.frames.elementsEqual(frames, by: { $0 === $1 }) else { return }
      self.frames = frames
      imageLayer.removeAllAnimations()
      imageLayer.speed = 1
      imageLayer.timeOffset = 0
      imageLayer.beginTime = 0
      imageLayer.contents = frames.first
      if frames.count > 1 {
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = frames
        animation.keyTimes = frames.indices.map { NSNumber(value: Double($0) / Double(frames.count)) }
        animation.calculationMode = .discrete
        let interval = RunnerConfig.previewFrameInterval.components
        animation.duration = Double(frames.count) * (Double(interval.seconds) + Double(interval.attoseconds) / 1e18)
        animation.repeatCount = .infinity
        imageLayer.add(animation, forKey: "preview")
      }
      LayerAnimationPlayback.setPaused(lastVisibility != true, on: imageLayer)
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      observations.removeAll()
      if let window {
        let center = NotificationCenter.default
        center.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: window)
          .merge(
            with: center.publisher(for: NSWindow.didMiniaturizeNotification, object: window),
            center.publisher(for: NSWindow.didDeminiaturizeNotification, object: window)
          )
          .sink { [weak self] _ in self?.publishVisibility() }
          .store(in: &observations)
        center.publisher(for: NSWindow.willCloseNotification, object: window)
          .sink { [weak self] _ in self?.publishVisibility(false) }
          .store(in: &observations)
      }
      publishVisibility()
    }

    func stopObserving() {
      observations.removeAll()
      publishVisibility(false)
      imageLayer.removeAllAnimations()
      imageLayer.contents = nil
      frames.removeAll()
    }

    private func publishVisibility(_ forced: Bool? = nil) {
      let visible = forced ?? window.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false
      guard visible != lastVisibility else { return }
      lastVisibility = visible
      LayerAnimationPlayback.setPaused(!visible, on: imageLayer)
    }
  }
}
