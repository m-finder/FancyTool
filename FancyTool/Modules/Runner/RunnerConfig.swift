import CoreGraphics

enum RunnerConfig {
  static let baseSize: CGFloat = 22
  static let previewFrameInterval: Duration = .milliseconds(120)
  static let minFPS: Double = 5
  static let maxFPS: Double = 60
  static let defaultIconName = "m-finder"
  static let defaultIconSize: CGFloat = 28
}
