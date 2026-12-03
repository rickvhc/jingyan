import AppKit
import JingyanInstallerCore

struct UpdateOperations {
    var check: (String) async throws -> ReleaseUpdate?
    var download: (ReleaseAsset, URL, @escaping @Sendable (Double) -> Void) async throws -> URL

    static func live() -> Self {
        let service = ReleaseUpdateService()
        return Self(check: { try await service.check(currentVersion: $0) }, download: {
            try await service.download($0, directory: $1, progress: $2)
        })
    }
}

@MainActor
final class UpdateViewModel: ObservableObject {
    @Published var automaticChecks: Bool {
        didSet { defaults.set(automaticChecks, forKey: Self.automaticKey) }
    }
    @Published private(set) var checking = false
    @Published private(set) var upToDate = false
    @Published private(set) var release: ReleaseUpdate?
    @Published private(set) var error: ReleaseUpdateError?
    @Published private(set) var downloadProgress: Double?
    @Published private(set) var downloadedURL: URL?
    let currentVersion: String
    var updateAvailable: Bool { release != nil }
    private static let automaticKey = "jingyan.updates.automatic"
    private static let lastCheckKey = "jingyan.updates.lastCheck"
    private let defaults: UserDefaults
    private let operations: UpdateOperations
    private let now: () -> Date
    private let directory: URL
    private let open: (URL) -> Void
    private var startupAttempted = false
    private var downloadTask: Task<URL, Error>?
    private var downloadID: UUID?

    init(currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
            as? String ?? "0.1.0", defaults: UserDefaults = .standard,
         operations: UpdateOperations = .live(), now: @escaping () -> Date = Date.init,
         directory: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0],
         open: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }) {
        self.currentVersion = currentVersion
        self.defaults = defaults
        self.operations = operations
        self.now = now
        self.directory = directory
        self.open = open
        automaticChecks = defaults.object(forKey: Self.automaticKey) as? Bool ?? true
    }

    func startup() async {
        guard !startupAttempted else { return }
        startupAttempted = true
        guard automaticChecks else { return }
        if let last = defaults.object(forKey: Self.lastCheckKey) as? Date,
           now().timeIntervalSince(last) < 86_400 { return }
        await check()
    }

    func check() async {
        guard !checking, downloadTask == nil else { return }
        checking = true
        error = nil
        upToDate = false
        downloadedURL = nil
        defaults.set(now(), forKey: Self.lastCheckKey)
        defer { checking = false }
        do {
            release = try await operations.check(currentVersion)
            upToDate = release == nil
        } catch {
            self.error = error as? ReleaseUpdateError ?? .network
        }
    }

    func download() async {
        guard let release, !checking, downloadTask == nil else { return }
        let id = UUID()
        downloadID = id
        error = nil
        downloadedURL = nil
        downloadProgress = 0
        let operation = operations.download
        let directory = directory
        let task = Task {
            try await operation(release.asset, directory) { [weak self] value in
                Task { @MainActor [weak self] in
                    guard let self, self.downloadID == id, self.downloadProgress != nil else { return }
                    self.downloadProgress = min(max(value, 0), 1)
                }
            }
        }
        downloadTask = task
        do {
            let url = try await task.value
            guard downloadID == id, !task.isCancelled else { return }
            downloadedURL = url
        } catch {
            guard downloadID == id else { return }
            if !(error is CancellationError) { self.error = error as? ReleaseUpdateError ?? .network }
        }
        guard downloadID == id else { return }
        downloadID = nil
        downloadTask = nil
        downloadProgress = nil
    }

    func cancelDownload() {
        downloadID = nil
        downloadTask?.cancel()
        downloadTask = nil
        downloadProgress = nil
    }

    func openDownload() {
        guard let downloadedURL, downloadTask == nil else { return }
        open(downloadedURL)
    }
}
