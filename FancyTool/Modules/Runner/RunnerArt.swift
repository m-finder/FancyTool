import CoreGraphics
import Foundation
import ImageIO

/// Original pixel-art frames share one canvas and scale. No body parts are
/// stretched or interpolated when the companion changes activities.
enum RunnerArt {
  static let size = CGSize(width: 26, height: 22)

  enum Sheet: String {
    case idle, walking, settling, busy, eating, barking, fetching, photographing
    case lowBattery = "low-battery"
    case petting, happy, hops, burping, waking, napping, confused, surfing, heart, stretching

    func frames(_ count: Int) -> [Sprite] {
      (0..<count).map { Sprite(self, $0) }
    }
  }

  struct Sprite: Equatable {
    let sheet: Sheet
    let index: Int

    init(_ sheet: Sheet, _ index: Int) {
      self.sheet = sheet
      self.index = index
    }

    static let standing = Sprite(.idle, 0)
    static let asleep = Sprite(.napping, 0)
    static let spent = Sprite(.lowBattery, 0)
    static let facing = Sprite(.stretching, 1)
  }

  private static let run = Sheet.walking.frames(6)
  private static let settling: [Sprite] = [.standing] + Sheet.settling.frames(2) + [.asleep]
  private static let sprint = Sheet.busy.frames(6)
  private static let eating = Sheet.eating.frames(10)
  private static let barking = Sheet.barking.frames(9)
  private static let fetch = Sheet.fetching.frames(33)
  private static let photograph = Sheet.photographing.frames(28)
  private static let spinning = Sheet.happy.frames(14)
  private static let petting = Sheet.petting.frames(49)
  private static let hops = Sheet.hops.frames(17)
  private static let burping = Sheet.burping.frames(24)
  private static let waking = Sheet.waking.frames(41)
  private static let napping = Sheet.napping.frames(16)
  private static let confused = Sheet.confused.frames(25)
  private static let surfing: [Sprite] = [.standing, run[1]] + Sheet.surfing.frames(41) + [.standing]
  private static let heart: [Sprite] = [.facing] + Sheet.heart.frames(33) + [.facing, .standing]

  // NSCache synchronizes access and can discard frames under memory pressure.
  private final class FrameCache: @unchecked Sendable {
    let sheets = NSCache<NSString, CGImage>()
    let images = NSCache<NSString, CGImage>()
    init() {
      images.countLimit = 96
      images.totalCostLimit = 2 * 1024 * 1024
    }
  }
  private static let frameCache = FrameCache()

  private static func loadSheet(_ sheet: Sheet, mask: Bool = false) -> CGImage? {
    let name = "nan-guo-" + sheet.rawValue + (mask ? "-mask" : "")
    if let image = frameCache.sheets.object(forKey: name as NSString) { return image }
    guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    frameCache.sheets.setObject(image, forKey: name as NSString)
    return image
  }

  static func sequence(for state: RunnerState) -> [Sprite] {
    switch state {
    case .running: sprint
    case .eating: eating
    case .sleeping: napping
    case .lowBattery: [.spent]
    case .petting: petting
    case .spinning: spinning
    case .happy, .cheering: hops
    case .fetching: fetch
    case .photographing: photograph
    case .barking: barking
    case .burping: burping
    case .waking: waking
    case .confused, .wifiOff: confused
    case .surfing: surfing
    case .heart: heart
    }
  }

  static func sprite(state: RunnerState, elapsed: TimeInterval) -> Sprite {
    let sequence = sequence(for: state)
    let elapsed = elapsed.isFinite ? max(0, elapsed) : 0
    let time =
      state.loops ? elapsed.truncatingRemainder(dividingBy: state.cycleDuration) : min(elapsed, state.cycleDuration)
    return sequence[min(sequence.count - 1, Int(time / state.frameDuration))]
  }

  static func transitionSprites(from source: Sprite, to state: RunnerState) -> [Sprite] {
    if state.isReaction { return [] }
    let source: Sprite = switch source {
    case _ where source.sheet == .napping: .asleep
    case barking.last, fetch.first, fetch.last, photograph.last: .standing
    default: source
    }
    let target = sequence(for: state)[0]
    guard source != target else { return [] }
    let lyingDown = state == .sleeping || state == .lowBattery
    if source.sheet == .happy { return lyingDown ? Array(settling.dropFirst()) : [] }
    if lyingDown && (source == .asleep || source == .spent) { return [] }
    var frames: [Sprite]
    if let index = sprint.firstIndex(of: source) {
      if state == .running { return [] }
      let contact = index <= 2 ? 2 : 5
      frames = Array(run[index...contact]) + [.standing]
    } else if let index = settling.firstIndex(of: source == .spent ? .asleep : source) {
      frames = Array(settling[...index].reversed())
    } else {
      if source.sheet == .hops, state == .running { return [] }
      frames = [source, .standing]
    }
    if lyingDown {
      frames += settling.dropFirst()
    } else if state == .running {
      frames += [run[5], run[0]]
    }
    return frames
  }

  static func previewIndex(for state: RunnerState) -> Int {
    switch state {
    case .petting: 15
    case .spinning: 6
    case .happy, .cheering: 4
    case .eating: 2
    case .fetching: 17
    case .photographing: 13
    case .barking: 4
    case .burping: 9
    case .waking: 12
    case .sleeping: 8
    case .confused, .wifiOff: 7
    case .surfing: 21
    case .heart: 15
    default: 0
    }
  }

  static func frames(for state: RunnerState, scale: CGFloat, masked: Bool = false) -> [CGImage] {
    frames(for: sequence(for: state), scale: scale, masked: masked && state != .eating && state != .fetching)
  }

  static func frames(for sprites: [Sprite], scale: CGFloat, masked: Bool = false) -> [CGImage] {
    sprites.compactMap { frame(sprite: $0, scale: scale, masked: masked) }
  }

  static func frame(state: RunnerState, index: Int, scale: CGFloat) -> CGImage? {
    let sequence = sequence(for: state)
    let index =
      state.loops
      ? ((index % sequence.count) + sequence.count) % sequence.count : min(sequence.count - 1, max(0, index))
    return frame(sprite: sequence[index], scale: scale)
  }

  static func frame(sprite: Sprite, scale: CGFloat, masked: Bool = false) -> CGImage? {
    let scale = scale.isFinite ? max(1, scale) : 1
    let key = "\(sprite.sheet.rawValue):\(sprite.index):\(scale):\(masked)" as NSString
    if let image = frameCache.images.object(forKey: key) { return image }
    let crop = CGRect(x: sprite.index * 80, y: 9, width: 80, height: 62)
    guard let spriteImage = loadSheet(sprite.sheet)?.cropping(to: crop),
      let context = CGContext(
        data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.interpolationQuality = .none
    // The sheet is five eighths of the original resolution.
    context.scaleBy(x: scale / 2.8125, y: scale / 2.8125)
    let bounds = CGRect(x: -6.25, y: 0, width: 80, height: 62)
    context.draw(spriteImage, in: bounds)
    if masked, let mask = loadSheet(sprite.sheet, mask: true)?.cropping(to: crop) {
      context.draw(mask, in: bounds)
    }
    guard let image = context.makeImage() else { return nil }
    frameCache.images.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
    return image
  }
}
