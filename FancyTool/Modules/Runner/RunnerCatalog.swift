import AppKit

@MainActor
final class RunnerCatalog: ObservableObject {
  static let shared = RunnerCatalog()
  @Published private(set) var cachedRunners: [RunnerModel] = []
  @Published private(set) var isImporting = false
  @Published var importError: String?
  private let store = RunnerStore()
  private var isLoaded = false
  private var isLoading = false
  private var preparedID: String?

  private init() {}

  func runner(id: String) -> RunnerModel? {
    cachedRunners.first { $0.id.uuidString == id }
  }

  func load() {
    guard !isLoaded, !isLoading else { return }
    isLoading = true
    store.load(includeAllDefaults: true) { [weak self] result in
      guard let self else { return }
      self.isLoading = false
      if case .success = result { self.isLoaded = true }
      self.receive(result)
    }
  }

  func prepare(id: String) async -> RunnerModel? {
    guard !id.isEmpty else { return nil }
    if isLoaded || preparedID == id, let runner = runner(id: id) { return runner }
    return await withCheckedContinuation { continuation in
      store.load(selectedID: id) { [weak self] result in
        guard let self else { continuation.resume(returning: nil); return }
        self.receive(result, validateSelection: AppState.shared.runnerID == id)
        if case .success = result, let runner = self.runner(id: id) {
          self.preparedID = id
          continuation.resume(returning: runner)
        } else { continuation.resume(returning: nil) }
      }
    }
  }

  func add(url: URL) {
    guard !isImporting else { return }
    isImporting = true
    store.add(url: url) { [weak self] result in
      self?.isImporting = false
      self?.receive(result)
    }
  }

  func remove(id: UUID) {
    store.remove(id: id) { [weak self] result in
      self?.receive(result)
      if case .success = result, AppState.shared.runnerID == id.uuidString {
        AppState.shared.runnerID = ""
        Runner.shared.change()
      }
    }
  }

  private func receive(_ result: Result<[RunnerModel], Error>, validateSelection: Bool = true) {
    switch result {
    case .success(let runners):
      if !cachedRunners.elementsEqual(runners, by: {
        $0.id == $1.id && $0.isDefault == $1.isDefault && $0.frameNumber == $1.frameNumber
          && $0.dataFileName == $1.dataFileName && $0.createdAt == $1.createdAt
      }) { cachedRunners = runners }
      let selectedID = AppState.shared.runnerID
      if validateSelection, !selectedID.isEmpty && !runners.contains(where: { $0.id.uuidString == selectedID }) {
        AppState.shared.runnerID = ""
        Runner.shared.change()
      }
    case .failure(let error): importError = error.localizedDescription
    }
  }
}
