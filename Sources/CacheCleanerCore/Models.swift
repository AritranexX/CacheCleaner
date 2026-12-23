import Foundation

/// Where a cache belongs in the app.
public enum CacheCategory: String, CaseIterable, Sendable {
    case apps
    case developer
    case trash
}

/// One cache file or folder that passed every safety rule and uses more than the size limit.
public struct CacheItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let path: String
    public let name: String
    public let parentPath: String
    public let isDirectory: Bool
    public let sizeBytes: Int64
    public let category: CacheCategory

    public init(
        path: String,
        name: String? = nil,
        parentPath: String? = nil,
        isDirectory: Bool,
        sizeBytes: Int64,
        category: CacheCategory
    ) {
        self.path = path
        self.name = name ?? PathTools.basename(path)
        self.parentPath = parentPath ?? PathTools.dirname(path)
        self.isDirectory = isDirectory
        self.sizeBytes = sizeBytes
        self.category = category
        self.id = path
    }
}

public enum ScanPhase: Sendable {
    case discovering
    case measuring
}

/// A live view of a running scan. The scanner sends these at a limited rate so the UI stays smooth.
public struct ScanProgress: Sendable {
    public var phase: ScanPhase
    public var directoriesVisited: Int
    public var entriesScanned: Int
    public var inaccessibleCount: Int
    public var candidateCount: Int
    public var measuredCount: Int
    public var currentPath: String

    public init(
        phase: ScanPhase,
        directoriesVisited: Int,
        entriesScanned: Int,
        inaccessibleCount: Int,
        candidateCount: Int,
        measuredCount: Int,
        currentPath: String
    ) {
        self.phase = phase
        self.directoriesVisited = directoriesVisited
        self.entriesScanned = entriesScanned
        self.inaccessibleCount = inaccessibleCount
        self.candidateCount = candidateCount
        self.measuredCount = measuredCount
        self.currentPath = currentPath
    }
}

public struct ScanSummary: Sendable {
    public let directoriesScanned: Int
    public let entriesScanned: Int
    public let inaccessibleCount: Int
    public let elapsed: TimeInterval
    public let wasCancelled: Bool
    public let candidatesConsidered: Int

    public init(
        directoriesScanned: Int,
        entriesScanned: Int,
        inaccessibleCount: Int,
        elapsed: TimeInterval,
        wasCancelled: Bool,
        candidatesConsidered: Int
    ) {
        self.directoriesScanned = directoriesScanned
        self.entriesScanned = entriesScanned
        self.inaccessibleCount = inaccessibleCount
        self.elapsed = elapsed
        self.wasCancelled = wasCancelled
        self.candidatesConsidered = candidatesConsidered
    }
}

public struct ScanResult: Sendable {
    public let items: [CacheItem]
    public let summary: ScanSummary

    public init(items: [CacheItem], summary: ScanSummary) {
        self.items = items
        self.summary = summary
    }
}

/// A thread-safe stop button shared between the UI and scanner workers.
public final class ScanToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

/// Used by the core tests and by the scanner internally.
enum PathTools {
    static func join(_ directory: String, _ name: String) -> String {
        if directory == "/" { return "/" + name }
        if directory.hasSuffix("/") { return directory + name }
        return directory + "/" + name
    }

    static func dirname(_ path: String) -> String {
        guard let slash = path.lastIndexOfSlash else { return path }
        if slash == path.startIndex { return "/" }
        return String(path[..<slash])
    }

    static func basename(_ path: String) -> String {
        guard let slash = path.lastIndexOfSlash else { return path }
        let start = path.index(after: slash)
        return String(path[start...])
    }
}

private extension String {
    var lastIndexOfSlash: String.Index? {
        lastIndex(of: "/")
    }
}

struct RawCacheCandidate {
    let path: String
    let name: String
    let isDirectory: Bool
    let category: CacheCategory
    /// Files have a known size at discovery time. Folders are measured later.
    let knownFileSize: Int64?
}
