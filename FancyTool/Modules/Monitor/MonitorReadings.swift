import Foundation
import SystemInfoKit

struct MonitorReadings: Equatable {
  let cpu: Double?
  let memory: Double?
  let storage: Double?
  let battery: Double?
  let batterySymbol: String
  let upload: Rate
  let download: Rate

  struct Rate: Equatable {
    let bytes: Double?
    let text: String
    let full: String
    let locale: Locale

    @MainActor
    init(_ bytes: Double?, compact: Bool, locale: Locale, previous: Rate?) {
      if let previous, previous.bytes == bytes, previous.locale == locale {
        self = previous
        return
      }
      self.bytes = bytes
      self.locale = locale
      full = MonitorByteFormatter.string(bytes, locale: locale)
      text = compact ? MonitorRateFormatter.compact(bytes) : full
    }
  }

  var networkDescription: String { "↑ \(upload.full)/s  ↓ \(download.full)/s" }

  @MainActor
  init(_ bundle: SystemInfoBundle?, cpu: Bool, memory: Bool, storage: Bool, battery: Bool, network: Bool,
       previous: Self? = nil) {
    func finite(_ value: Double?) -> Double? {
      value.flatMap { $0.isFinite ? $0 : nil }
    }
    self.cpu = cpu ? finite(bundle?.cpuInfo?.percentage.value) : nil
    self.memory = memory ? finite(bundle?.memoryInfo?.percentage.value) : nil
    self.storage = storage ? finite(bundle?.storageInfo?.percentage.value) : nil
    self.battery = battery ? finite(bundle?.batteryInfo?.percentage.value) : nil
    batterySymbol = battery ? bundle?.batteryInfo?.icon ?? "battery.50percent" : "battery.50percent"
    let compact = network && (cpu || memory || storage || battery)
    let info = network ? bundle?.networkInfo : nil
    let locale = Locale.current
    upload = Rate(info?.upload.byteCount, compact: compact, locale: locale, previous: previous?.upload)
    download = Rate(info?.download.byteCount, compact: compact, locale: locale, previous: previous?.download)
  }

  @MainActor
  func hasSameDisplay(as other: Self) -> Bool {
    func percentage(_ value: Double?) -> String {
      PercentText.whole(value.map { min(100, max(0, $0)) })
    }
    return percentage(cpu) == percentage(other.cpu)
      && percentage(memory) == percentage(other.memory)
      && percentage(storage) == percentage(other.storage)
      && percentage(battery) == percentage(other.battery)
      && batterySymbol == other.batterySymbol
      && upload.text == other.upload.text
      && download.text == other.download.text
  }
}
