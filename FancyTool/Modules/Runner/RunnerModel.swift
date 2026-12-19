import Foundation
import ImageIO

struct RunnerModel: Identifiable, Codable, Hashable, Sendable {
  let id: UUID
  let isDefault: Bool
  let frameNumber: Int
  let dataFileName: String
  let createdAt: Date

  var isPowerStar: Bool { id.uuidString == "10007B46-EB35-4625-BB4A-BC0A25C3310B" }

  static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
  func hash(into hasher: inout Hasher) { hasher.combine(id) }

  func imageSource() -> CGImageSource? {
    guard let url = try? RunnerStore.mediaURL(dataFileName) else { return nil }
    return CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
  }
}
