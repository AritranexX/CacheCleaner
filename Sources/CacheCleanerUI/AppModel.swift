import Foundation
import AppKit
import Combine
import CacheCleanerCore

enum CategoryFilter: String, CaseIterable, Identifiable {
    case all
    case apps
    case developer
    case trash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All caches"
        case .apps: return "App caches"
        case .developer: return "Developer"
        case .trash: return "Trash"
        }
    }

    var iconName: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .apps: return "square.stack.3d.up.fill"
        case .developer: return "hammer.fill"
        case .trash: return "trash.fill"
        }
    }

    func includes(_ category: CacheCategory) -> Bool {
        switch self {
        case .all: return true
        case .apps: return category == .apps
        case .developer: return category == .developer
        case .trash: return category == .trash
        }
    }
}

struct ToastMessage: Identifiable, Equatable {
    enum Kind {
        case success
        case info
    }

    let id = UUID()
    let text: String
    let kind: Kind
}

enum AppAlert: Identifiable {
    case confirmErase(id: UUID, count: Int, bytes: Int64)
    case deleteFailures(id: UUID, succeededCount: Int, failures: [DeleteFailure])

    var id: UUID {
        switch self {
        case .confirmErase(let id, _, _): return id
        case .deleteFailures(let id, _, _): return id
        }
    }
}

@MainActor
public final class AppModel: ObservableObject {
    let rules: CacheRules
    private let scanner: DiskScanner
    private let deleter: CacheDeleter

    @Published var items: [CacheItem] = []
    @Published var selectedIDs: Set<String> = []
    @Published public private(set) var isScanning = false
    @Published public private(set) var isStopping = false
    @Published public private(set) var isDeleting = false
    @Published private(set) var progress: ScanProgress
    @Published private(set) var scanSummary: ScanSummary?
    @Published private(set) var hasCompletedScan = false
    @Published private(set) var lastAttemptWasCancelled = false
    @Published var filter: CategoryFilter = .all
    @Published var searchText: String = ""
    @Published var activeAlert: AppAlert?
    @Published var toast: ToastMessage?
    @Published private(set) var accessGranted = false
    @Published private(set) var failedMessages: [String: String] = [:]
    @Published private(set) var lastFreedBytes: Int64 = 0
    @Published private(set) var deletingCount = 0
    @Published private(set) var deletingBytes: Int64 = 0

    private var scanToken: ScanToken?
    private var scanTask: Task<Void, Never>?
    private var deleteTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var hasAutoScanned = false

    public init(rules: CacheRules = CacheRules()) {
        self.rules = rules
        self.scanner = DiskScanner(rules: rules)
        self.deleter = CacheDeleter(rules: rules)
        self.progress = ScanProgress(
            phase: .discovering,
            directoriesVisited: 0,
            entriesScanned: 0,
            inaccessibleCount: 0,
            candidateCount: 0,
            measuredCount: 0,
            currentPath: rules.rootPath
        )
        self.accessGranted = FullDiskAccess.isGranted(homePath: rules.homePath)
    }

    // MARK: - Derived values

    var filteredItems: [CacheItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            guard filter.includes(item.category) else { return false }
            guard !query.isEmpty else { return true }
            return item.name.localizedCaseInsensitiveContains(query)
                || item.path.localizedCaseInsensitiveContains(query)
                || item.parentPath.localizedCaseInsensitiveContains(query)
        }
    }

    func count(for filter: CategoryFilter) -> Int {
        items.reduce(0) { filter.includes($1.category) ? $0 + 1 : $0 }
    }

    var totalFoundBytes: Int64 {
        items.reduce(0) { $0 + $1.sizeBytes }
    }

    var isFiltering: Bool {
        filter != .all || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var filteredBytes: Int64 {
        filteredItems.reduce(0) { $0 + $1.sizeBytes }
    }

    /// Selected items that are visible under the current filter and search.
    /// Erase actions only ever touch these, so hidden selections are never deleted by surprise.
    var selectedItems: [CacheItem] {
        filteredItems.filter { selectedIDs.contains($0.id) }
    }

    public var selectedCount: Int {
        selectedItems.count
    }

    var selectedBytes: Int64 {
        selectedItems.reduce(0) { $0 + $1.sizeBytes }
    }

    var allVisibleSelected: Bool {
        let visible = filteredItems
        return !visible.isEmpty && visible.allSatisfy { selectedIDs.contains($0.id) }
    }

    var someVisibleSelected: Bool {
        let visible = filteredItems
        let includes = visible.contains { selectedIDs.contains($0.id) }
        return includes && !allVisibleSelected
    }

    // MARK: - Lifecycle

    func onAppear() {
        guard !hasAutoScanned else { return }
        hasAutoScanned = true
        refreshAccessStatus()
        // The environment switch is useful for screenshots or for opening the app without a scan.
        if ProcessInfo.processInfo.environment["CACHECLEANER_NO_AUTOSCAN"] != "1" {
            startScan()
        }
    }

    func refreshAccessStatus() {
        accessGranted = FullDiskAccess.isGranted(homePath: rules.homePath)
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Scanning

    public func startScan() {
        guard !isScanning, !isDeleting else { return }
        let token = ScanToken()
        scanToken = token
        isScanning = true
        isStopping = false
        hasCompletedScan = false
        lastAttemptWasCancelled = false
        scanSummary = nil
        items = []
        selectedIDs = []
        failedMessages = [:]
        lastFreedBytes = 0
        activeAlert = nil
        progress = ScanProgress(
            phase: .discovering,
            directoriesVisited: 0,
            entriesScanned: 0,
            inaccessibleCount: 0,
            candidateCount: 0,
            measuredCount: 0,
            currentPath: rules.rootPath
        )

        let scanner = self.scanner
        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let result = scanner.scan(progress: { [weak self] update in
                Task { @MainActor [weak self] in
                    guard let self, self.isScanning, !token.isCancelled else { return }
                    self.progress = update
                }
            }, isCancelled: { token.isCancelled })

            await MainActor.run { [weak self] in
                self?.finishScan(result, token: token)
            }
        }
    }

    public func cancelScan() {
        guard isScanning, !isStopping else { return }
        isStopping = true
        scanToken?.cancel()
    }

    private func finishScan(_ result: ScanResult, token: ScanToken) {
        guard scanToken === token else { return }
        scanToken = nil
        scanTask = nil
        isScanning = false
        isStopping = false
        scanSummary = result.summary

        if result.summary.wasCancelled {
            progress = ScanProgress(
                phase: progress.phase,
                directoriesVisited: result.summary.directoriesScanned,
                entriesScanned: result.summary.entriesScanned,
                inaccessibleCount: result.summary.inaccessibleCount,
                candidateCount: result.summary.candidatesConsidered,
                measuredCount: progress.measuredCount,
                currentPath: ""
            )
            items = []
            selectedIDs = []
            hasCompletedScan = false
            lastAttemptWasCancelled = true
            return
        }

        progress = ScanProgress(
            phase: .measuring,
            directoriesVisited: result.summary.directoriesScanned,
            entriesScanned: result.summary.entriesScanned,
            inaccessibleCount: result.summary.inaccessibleCount,
            candidateCount: result.summary.candidatesConsidered,
            measuredCount: result.summary.candidatesConsidered,
            currentPath: ""
        )
        items = result.items
        selectedIDs = Set(result.items.map(\.id))
        hasCompletedScan = true
        lastAttemptWasCancelled = false
        refreshAccessStatus()
    }

    // MARK: - Selection

    func toggle(_ item: CacheItem) {
        guard !isDeleting else { return }
        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
    }

    func toggleAllVisible() {
        guard !isDeleting else { return }
        let visible = filteredItems
        if allVisibleSelected {
            for item in visible { selectedIDs.remove(item.id) }
        } else {
            for item in visible { selectedIDs.insert(item.id) }
        }
    }

    func clearFilters() {
        filter = .all
        searchText = ""
    }

    // MARK: - Permanent erase

    public func requestErase() {
        guard !isScanning, !isDeleting else { return }
        let chosen = selectedItems
        guard !chosen.isEmpty else { return }
        let bytes = chosen.reduce(Int64(0)) { $0 + $1.sizeBytes }
        activeAlert = .confirmErase(id: UUID(), count: chosen.count, bytes: bytes)
    }

    func confirmErase() {
        guard !isScanning, !isDeleting else { return }
        let chosen = selectedItems
        guard !chosen.isEmpty else { return }
        activeAlert = nil
        isDeleting = true
        deletingCount = chosen.count
        deletingBytes = chosen.reduce(Int64(0)) { $0 + $1.sizeBytes }

        let deleter = self.deleter
        deleteTask = Task.detached(priority: .userInitiated) { [weak self] in
            let report = deleter.delete(chosen)
            await MainActor.run { [weak self] in
                self?.finishDelete(report, requested: chosen)
            }
        }
    }

    private func finishDelete(_ report: DeleteReport, requested: [CacheItem]) {
        isDeleting = false
        deleteTask = nil

        let removed = Set(report.succeeded)
        for path in removed {
            failedMessages[path] = nil
        }
        items.removeAll { removed.contains($0.path) }
        for item in requested {
            selectedIDs.remove(item.id)
        }
        for failure in report.failed {
            failedMessages[failure.path] = failure.reason
        }
        lastFreedBytes += report.freedBytes

        if report.failed.isEmpty {
            if report.succeeded.count == 1 {
                showToast("Freed \(UIFormat.bytes(report.freedBytes))", kind: .success)
            } else {
                showToast("Freed \(UIFormat.bytes(report.freedBytes)) · \(report.succeeded.count) caches erased", kind: .success)
            }
        } else if report.succeeded.isEmpty {
            activeAlert = .deleteFailures(id: UUID(), succeededCount: 0, failures: report.failed)
        } else {
            showToast("Freed \(UIFormat.bytes(report.freedBytes)). Some caches were not erased.", kind: .info)
            activeAlert = .deleteFailures(id: UUID(), succeededCount: report.succeeded.count, failures: report.failed)
        }
    }

    // MARK: - Toast

    private func showToast(_ text: String, kind: ToastMessage.Kind) {
        let message = ToastMessage(text: text, kind: kind)
        toastTask?.cancel()
        toast = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled, let self, self.toast?.id == message.id else { return }
            self.toast = nil
        }
    }
}

#if DEBUG
extension AppModel {
    /// Development-only hook for the offscreen snapshot tool. It is not compiled into release apps.
    func setSnapshotState(
        items: [CacheItem] = [],
        selectedIDs: Set<String>? = nil,
        isScanning: Bool = false,
        isStopping: Bool = false,
        isDeleting: Bool = false,
        progress: ScanProgress? = nil,
        scanSummary: ScanSummary? = nil,
        hasCompletedScan: Bool = false,
        lastAttemptWasCancelled: Bool = false,
        filter: CategoryFilter = .all,
        searchText: String = "",
        toast: ToastMessage? = nil,
        accessGranted: Bool = true,
        failedMessages: [String: String] = [:],
        lastFreedBytes: Int64 = 0,
        deletingCount: Int = 0,
        deletingBytes: Int64 = 0
    ) {
        self.items = items
        self.selectedIDs = selectedIDs ?? Set(items.map(\.id))
        self.isScanning = isScanning
        self.isStopping = isStopping
        self.isDeleting = isDeleting
        if let progress { self.progress = progress }
        self.scanSummary = scanSummary
        self.hasCompletedScan = hasCompletedScan
        self.lastAttemptWasCancelled = lastAttemptWasCancelled
        self.filter = filter
        self.searchText = searchText
        self.toast = toast
        self.accessGranted = accessGranted
        self.failedMessages = failedMessages
        self.lastFreedBytes = lastFreedBytes
        self.deletingCount = deletingCount
        self.deletingBytes = deletingBytes
        self.activeAlert = nil
        self.hasAutoScanned = true
    }
}
#endif
