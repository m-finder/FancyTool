import AppKit
import Combine
import Network

@MainActor
final class Runner: NSObject, CAAnimationDelegate {
  static let shared = Runner()

  private let item: NSStatusItem = {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.autosaveName = "FancyTool.Runner"
    return item
  }()

  var statusButton: NSStatusBarButton? { item.button }
  private var cancellables = Set<AnyCancellable>()
  private var renderedScale: CGFloat = 0
  private var defaultIcons: [CGFloat: NSImage] = [:]
  private var screenChangeWork: DispatchWorkItem?
  private var startupHopWork: DispatchWorkItem?
  private var frameLoadTask: Task<Void, Never>?
  private var smoothedCPU = 0.0
  private var lastCPUSample: UInt64?
  private var isCharging = false
  private var isMuted = false
  private var wifiPowered: Bool?
  private var batteryLevel: Double?
  private var displaySleeping = false
  private var systemSleeping = false
  private var userIdle = false
  private var networkMonitor: NWPathMonitor?
  private var networkAvailable = false
  private var lowPowerEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
  private var reduceMotionEnabled = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  private var companionBehavior = RunnerBehavior()
  private var renderedState: RunnerState?
  private var renderedRepeatCount = 1
  private var companionTime: TimeInterval = 0
  private var lastCompanionTick = ProcessInfo.processInfo.systemUptime
  private var companionRate = 1.0
  private var renderedSince: TimeInterval = 0
  private var transitionSprites: [RunnerArt.Sprite] = []
  private var companionAnimationGeneration: UInt64 = 0

  private var renderingScale: CGFloat {
    NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
  }

  private var shouldPause: Bool {
    companionSleeping || lowPowerEnabled || reduceMotionEnabled
  }

  private var companionSleeping: Bool {
    displaySleeping || systemSleeping || userIdle
  }

  private var companionPaused: Bool {
    companionSleeping || reduceMotionEnabled
  }

  private var targetCompanionRate: Double {
    RunnerPlayback.rate(cpu: smoothedCPU, lowPower: lowPowerEnabled)
  }

  func mount() {
    guard item.button != nil else { return }
    observe()
    reload()
  }

  func change() {
    RunnerFrameCache.shared.clear()
    reload()
  }

  private func reload() {
    startupHopWork?.cancel()
    startupHopWork = nil
    frameLoadTask?.cancel()
    frameLoadTask = nil
    companionAnimationGeneration &+= 1
    renderedScale = renderingScale
    renderedState = nil
    transitionSprites = []
    companionBehavior = RunnerBehavior()
    companionTime = 0
    lastCompanionTick = ProcessInfo.processInfo.systemUptime
    companionRate = companionPaused ? 0 : targetCompanionRate
    synchronizeFeedback()
    if AppState.shared.runnerCompanion {
      item.menu = nil
      item.button?.target = self
      item.button?.action = #selector(companionClicked)
      item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
      setWidth(RunnerArt.size.width)
      refreshBehavior()
      let work = DispatchWorkItem { [weak self] in
        guard let self, AppState.shared.runnerCompanion else { return }
        self.startupHopWork = nil
        self.companionBehavior.requestStartupHops()
        self.refreshBehavior()
      }
      startupHopWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
      return
    }

    item.button?.target = nil
    item.button?.action = nil
    item.menu = AppMenu.shared.menu
    item.button?.toolTip = nil
    RunnerLayer.shared.unmount()
    setWidth(RunnerConfig.defaultIconSize)
    showDefaultIcon()
    loadRunner()
  }

  private func showDefaultIcon() {
    if defaultIcons[renderedScale] == nil {
      defaultIcons[renderedScale] = NSImage(named: RunnerConfig.defaultIconName)?.resized(
        to: RunnerConfig.defaultIconSize)
    }
    item.button?.image = defaultIcons[renderedScale]
  }

  private func loadRunner() {
    let id = AppState.shared.runnerID
    guard !id.isEmpty else { return }
    let scale = renderedScale
    let generation = companionAnimationGeneration
    frameLoadTask?.cancel()
    frameLoadTask = Task { [weak self] in
      guard !Task.isCancelled, let runner = await RunnerCatalog.shared.prepare(id: id), !Task.isCancelled else {
        return
      }
      let frames = await RunnerFrameCache.shared.refresh(for: scale, runner: runner)
      guard !Task.isCancelled, let self, self.companionAnimationGeneration == generation,
        !AppState.shared.runnerCompanion, AppState.shared.runnerID == id,
        let first = frames.first
      else { return }
      self.frameLoadTask = nil
      self.setWidth(RunnerConfig.baseSize * CGFloat(first.width) / CGFloat(first.height))
      self.installAnimation(frames: frames, frameDuration: 1 / RunnerConfig.minFPS)
      self.refreshBehavior()
    }
  }

  private func setWidth(_ width: CGFloat) {
    if item.length != width { item.length = width }
    if item.button?.frame.width != width { item.button?.frame.size.width = width }
    let bounds = item.button?.bounds ?? .zero
    RunnerLayer.shared.layer?.frame =
      AppState.shared.runnerCompanion
      ? bounds.insetBy(dx: (bounds.width - RunnerArt.size.width) / 2, dy: 0)
      : bounds
  }

  private func installAnimation(frames: [CGImage], frameDuration: TimeInterval) {
    guard let button = item.button, let first = frames.first else { return }
    RunnerLayer.shared.mount(button: button, scale: renderedScale)
    guard let layer = RunnerLayer.shared.layer else { return }
    item.button?.image = nil
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.removeAllAnimations()
    layer.speed = 1
    layer.timeOffset = 0
    layer.beginTime = 0
    layer.contentsScale = renderedScale
    let sharp = RunnerFrameCache.shared.runner.map { $0.isDefault && !$0.isPowerStar } == true
    layer.magnificationFilter = sharp ? .nearest : .linear
    layer.minificationFilter = sharp ? .nearest : .linear
    layer.contents = first
    layer.isHidden = false
    layer.frame = item.button?.bounds ?? .zero
    guard frames.count > 1 else {
      CATransaction.commit()
      return
    }
    let animation = CAKeyframeAnimation(keyPath: "contents")
    animation.values = frames
    animation.keyTimes = frames.indices.map { NSNumber(value: Double($0) / Double(frames.count)) }
    animation.duration = Double(frames.count) * frameDuration
    animation.repeatCount = .infinity
    animation.calculationMode = .discrete
    layer.add(animation, forKey: "runner")
    CATransaction.commit()
  }

  private func refreshBehavior() {
    if AppState.shared.runnerCompanion {
      let now = ProcessInfo.processInfo.systemUptime
      let elapsed = max(0, now - lastCompanionTick)
      companionTime += elapsed * companionRate
      lastCompanionTick = now
      let state = companionBehavior.update(
        at: companionTime,
        isCharging: isCharging,
        displaySleeping: companionSleeping,
        batteryLevel: batteryLevel,
        isMuted: isMuted,
        wifiPowered: wifiPowered
      )
      if companionPaused {
        companionRate = 0
      } else if !state.loops || state == .sleeping || state == .wifiOff {
        companionRate = 1
      } else if companionRate == 0 || renderedState?.loops != true
        || renderedState == .sleeping || renderedState == .wifiOff
      {
        companionRate = targetCompanionRate
      } else {
        companionRate = RunnerPlayback.smoothedRate(
          current: companionRate, target: targetCompanionRate, elapsed: elapsed)
      }
      if renderedState != state || (state == .barking && companionTime - renderedSince >= state.cycleDuration) {
        installCompanionAnimation(state)
        item.button?.toolTip =
          String(localized: "Status pup") + " · " + state.title + "\n"
          + String(localized: "Click for head pats or a spin · Right-click for menu")
      }
      setPlaybackSpeed(Float(companionRate))
    } else if RunnerFrameCache.shared.runner != nil {
      let fps = RunnerConfig.minFPS + (RunnerConfig.maxFPS - RunnerConfig.minFPS) * smoothedCPU / 100
      setPlaybackSpeed(shouldPause ? 0 : Float(fps / RunnerConfig.minFPS))
    }
  }

  private func currentCompanionSprite() -> RunnerArt.Sprite? {
    guard let state = renderedState else { return nil }
    let elapsed = max(0, companionTime - renderedSince)
    if !transitionSprites.isEmpty, elapsed < RunnerState.transitionDuration {
      let frame = min(
        transitionSprites.count - 1,
        Int(elapsed / RunnerState.transitionDuration * Double(transitionSprites.count)))
      return transitionSprites[frame]
    }
    let actionElapsed = max(0, elapsed - (transitionSprites.isEmpty ? 0 : RunnerState.transitionDuration))
    return RunnerArt.sprite(
      state: state,
      elapsed: renderedRepeatCount > 1
        ? actionElapsed.truncatingRemainder(dividingBy: state.cycleDuration) : actionElapsed)
  }

  private func installCompanionAnimation(_ state: RunnerState) {
    guard let button = item.button else { return }
    let source = companionPaused ? nil : currentCompanionSprite()
    let frames = RunnerArt.frames(for: state, scale: renderedScale, masked: isMuted)
    guard let first = frames.first else { return }
    RunnerLayer.shared.mount(button: button, scale: renderedScale)
    guard let layer = RunnerLayer.shared.layer else { return }
    let sprites = source.map { RunnerArt.transitionSprites(from: $0, to: state) } ?? []
    let transition = RunnerArt.frames(for: sprites, scale: renderedScale, masked: isMuted)
    let delay = transition.isEmpty ? 0 : RunnerState.transitionDuration
    companionAnimationGeneration &+= 1

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.removeAllAnimations()
    layer.speed = 1
    layer.timeOffset = 0
    layer.beginTime = 0
    layer.contentsScale = renderedScale
    layer.magnificationFilter = .nearest
    layer.minificationFilter = .nearest
    layer.contents = first
    layer.isHidden = false
    let bounds = item.button?.bounds ?? .zero
    layer.frame = bounds.insetBy(dx: (bounds.width - RunnerArt.size.width) / 2, dy: 0)
    item.button?.image = nil
    let start = layer.convertTime(CACurrentMediaTime(), from: nil)

    func animation(_ images: [CGImage], duration: TimeInterval) -> CAKeyframeAnimation {
      let animation = CAKeyframeAnimation(keyPath: "contents")
      animation.values = images
      animation.keyTimes = images.indices.map { NSNumber(value: Double($0) / Double(images.count)) }
      animation.calculationMode = .discrete
      animation.duration = duration
      return animation
    }
    if frames.count > 1 {
      let action = animation(frames, duration: state.cycleDuration)
      action.beginTime = start + delay
      action.repeatCount = state.loops ? .infinity : Float(companionBehavior.repeatCount)
      action.fillMode = .forwards
      action.isRemovedOnCompletion = false
      if state.isReaction {
        action.delegate = self
        action.setValue(NSNumber(value: companionAnimationGeneration), forKey: "companionGeneration")
      }
      layer.add(action, forKey: "runner")
    }
    if !transition.isEmpty {
      let entry = animation(transition, duration: delay)
      entry.beginTime = start
      layer.add(entry, forKey: "companionTransition")
    }
    CATransaction.commit()
    transitionSprites = sprites
    renderedSince = companionTime
    renderedState = state
    renderedRepeatCount = companionBehavior.repeatCount
  }

  nonisolated func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
    guard flag, let generation = (anim.value(forKey: "companionGeneration") as? NSNumber)?.uint64Value else { return }
    Task { @MainActor [weak self] in
      guard let self, AppState.shared.runnerCompanion, !self.companionPaused,
        let state = self.renderedState, state.isReaction,
        self.companionAnimationGeneration == generation
      else { return }
      self.companionTime = max(
        self.companionTime,
        (self.renderedSince + state.cycleDuration * Double(self.renderedRepeatCount)).nextUp)
      self.lastCompanionTick = ProcessInfo.processInfo.systemUptime
      self.refreshBehavior()
    }
  }

  // Preserve the current frame/time when the CPU sample changes or playback pauses.
  private func setPlaybackSpeed(_ speed: Float) {
    guard let layer = RunnerLayer.shared.layer, layer.animationKeys()?.isEmpty == false else { return }
    // CPU smoothing changes by tiny amounts even when the visible pace is the
    // same. Avoid committing a new Core Animation clock for imperceptible drift.
    let nextSpeed = speed == 0 ? 0 : (speed * 20).rounded() / 20
    guard layer.speed != nextSpeed else { return }
    let now = CACurrentMediaTime()
    let localTime = layer.convertTime(now, from: nil)
    let parentTime = layer.superlayer?.convertTime(now, from: nil) ?? now
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.speed = nextSpeed
    layer.timeOffset = localTime
    layer.beginTime = parentTime
    CATransaction.commit()
  }

  @objc private func companionClicked() {
    if let event = NSApp.currentEvent, event.type == .rightMouseUp {
      guard let button = item.button else { return }
      NSMenu.popUpContextMenu(AppMenu.shared.menu, with: event, for: button)
      return
    }
    greet()
  }

  func greet() {
    guard AppState.shared.runnerCompanion, !companionPaused else { return }
    companionBehavior.requestGreeting()
    refreshBehavior()
  }

  private func synchronizeFeedback() {
    let enabled = AppState.shared.runnerCompanion && !companionPaused
    ClipboardEvents.setCompanionEnabled(enabled)
    DuoMetrics.shared.setCompanionWiFiFeedback(enabled)
    DuoMetrics.shared.setCompanionVolumeFeedback(AppState.shared.runnerCompanion && !companionSleeping)
    guard enabled != (networkMonitor != nil) else { return }
    if !enabled {
      networkMonitor?.cancel()
      networkMonitor = nil
      networkAvailable = false
      return
    }
    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = { [weak self, weak monitor] path in
      MainActor.assumeIsolated {
        guard let self, let monitor, self.networkMonitor === monitor else { return }
        if path.status == .satisfied {
          self.networkAvailable = true
        } else if path.status == .unsatisfied && self.networkAvailable {
          self.networkAvailable = false
          self.companionBehavior.requestReaction(.confused)
          self.refreshBehavior()
        }
      }
    }
    networkMonitor = monitor
    monitor.start(queue: .main)
  }

  private func reactToInteraction(_ event: InteractionFeedback.Event) {
    guard AppState.shared.runnerCompanion, !companionPaused,
      item.button?.window?.isVisible == true
    else { return }
    switch event {
    case .contentCopied: companionBehavior.requestReaction(.fetching)
    case .screenshotTaken: companionBehavior.requestReaction(.photographing)
    case .volumeChanged:
      guard !isMuted else { return }
      companionBehavior.requestReaction(.barking)
    case .signatureChanged: companionBehavior.requestReaction(.heart)
    case .wifiChanged: companionBehavior.requestReaction(.surfing)
    }
    refreshBehavior()
  }

  private func observe() {
    cancellables.removeAll()
    DuoMetrics.shared.$audio
      .map { $0.muted || $0.volume == 0 }
      .removeDuplicates()
      .sink { [weak self] muted in
        guard let self else { return }
        self.isMuted = muted
        guard AppState.shared.runnerCompanion, let state = self.renderedState else { return }
        if muted && state == .barking {
          self.renderedState = nil
          self.refreshBehavior()
        } else {
          self.refreshCompanionFrames()
        }
      }
      .store(in: &cancellables)
    DuoMetrics.shared.$wifiPowered
      .removeDuplicates()
      .sink { [weak self] powered in
        guard let self else { return }
        self.wifiPowered = powered
        self.refreshBehavior()
      }
      .store(in: &cancellables)
    InteractionFeedback.events
      .sink { [weak self] event in self?.reactToInteraction(event) }
      .store(in: &cancellables)
    MonitorMetrics.shared.$userIdle
      .removeDuplicates()
      .dropFirst()
      .sink { [weak self] idle in
        guard let self else { return }
        self.userIdle = idle
        self.synchronizeFeedback()
        self.refreshBehavior()
      }
      .store(in: &cancellables)
    MonitorMetrics.shared.$bundle
      .sink { [weak self] bundle in
        guard let self else { return }
        let sequence = MonitorMetrics.shared.sampleSequence
        if self.lastCPUSample != sequence {
          self.lastCPUSample = sequence
          let cpu = bundle?.cpuInfo?.percentage.value ?? 0
          let cpuUsage = cpu.isFinite ? min(100, max(0, cpu)) : 0
          self.smoothedCPU = self.smoothedCPU * 0.6 + cpuUsage * 0.4
        }
        self.isCharging = bundle?.batteryInfo?.isCharging ?? false
        self.batteryLevel = bundle?.batteryInfo.flatMap { $0.isInstalled ? $0.percentage.rawValue : nil }
        if AppState.shared.runnerCompanion && !self.companionPaused {
          self.companionBehavior.observePower(
            batteryLevel: self.batteryLevel, isPluggedIn: MonitorMetrics.shared.isPluggedIn,
            isCharging: self.isCharging)
        }
        self.refreshBehavior()
      }
      .store(in: &cancellables)

    NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
      .sink { [weak self] _ in self?.screenChanged() }
      .store(in: &cancellables)
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                 NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
      workspace.publisher(for: name)
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
          guard let self else { return }
          let wasSleeping = self.companionSleeping
          switch name {
          case NSWorkspace.screensDidSleepNotification: self.displaySleeping = true
          case NSWorkspace.screensDidWakeNotification: self.displaySleeping = false
          case NSWorkspace.willSleepNotification: self.systemSleeping = true
          default: self.systemSleeping = false
          }
          if AppState.shared.runnerCompanion, wasSleeping, !self.companionPaused {
            self.companionBehavior.requestReaction(.waking)
          }
          self.synchronizeFeedback()
          self.refreshBehavior()
        }
        .store(in: &cancellables)
    }
    NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
      .merge(with: workspace.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification))
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in
        guard let self else { return }
        self.lowPowerEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
        self.reduceMotionEnabled = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        self.synchronizeFeedback()
        self.refreshBehavior()
      }
      .store(in: &cancellables)
  }

  private func screenChanged() {
    guard screenChangeWork == nil, renderedScale != renderingScale else { return }
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.screenChangeWork = nil
      let scale = self.renderingScale
      guard self.renderedScale != scale else { return }
      self.renderedScale = scale
      if AppState.shared.runnerCompanion {
        self.refreshCompanionFrames()
      } else if AppState.shared.runnerID.isEmpty {
        self.showDefaultIcon()
      } else {
        self.loadRunner()
      }
    }
    screenChangeWork = work
    DispatchQueue.main.async(execute: work)
  }

  private func refreshCompanionFrames() {
    guard let state = renderedState, let layer = RunnerLayer.shared.layer,
      let parent = item.button?.layer, layer.superlayer === parent
    else {
      renderedState = nil
      refreshBehavior()
      return
    }
    let frames = RunnerArt.frames(for: state, scale: renderedScale, masked: isMuted)
    guard let first = frames.first else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.contentsScale = renderedScale
    layer.contents = first
    for key in ["runner", "companionTransition"] {
      guard let animation = layer.animation(forKey: key)?.copy() as? CAKeyframeAnimation else { continue }
      let values = key == "runner" ? frames : RunnerArt.frames(for: transitionSprites, scale: renderedScale, masked: isMuted)
      guard animation.values?.count == values.count else { continue }
      animation.values = values
      layer.add(animation, forKey: key)
    }
    CATransaction.commit()
  }
}
