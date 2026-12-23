import Foundation

public struct DeleteFailure: Sendable, Equatable {
    public let path: String
    public let reason: String

    public init(path: String, reason: String) {
        self.path = path
        self.reason = reason
    }
}

public struct DeleteReport: Sendable {
    public let succeeded: [String]
    public let failed: [DeleteFailure]
    public let freedBytes: Int64

    public init(succeeded: [String], failed: [DeleteFailure], freedBytes: Int64) {
        self.succeeded = succeeded
        self.failed = failed
        self.freedBytes = freedBytes
    }
}

/// Permanently removes selected caches. Items never go to Trash. Every path is checked again
/// immediately before removal so a stale or manipulated selection cannot remove anything else.
public struct CacheDeleter: Sendable {
    public let rules: CacheRules

    public init(rules: CacheRules = CacheRules()) {
        self.rules = rules
    }

    public func delete(_ items: [CacheItem]) -> DeleteReport {
        var succeeded: [String] = []
        var failed: [DeleteFailure] = []
        var freed: Int64 = 0
        let fileManager = FileManager.default

        for item in items {
            if let reason = rules.deletionRefusal(for: item.path, isDirectory: item.isDirectory) {
                failed.append(DeleteFailure(path: item.path, reason: reason))
                continue
            }

            do {
                try fileManager.removeItem(atPath: item.path)
                succeeded.append(item.path)
                freed += item.sizeBytes
            } catch {
                failed.append(DeleteFailure(path: item.path, reason: CacheDeleter.friendlyMessage(for: error)))
            }
        }

        return DeleteReport(succeeded: succeeded, failed: failed, freedBytes: freed)
    }

    static func friendlyMessage(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain {
            switch nsError.code {
            case Int(EPERM), Int(EACCES):
                return "Permission denied."
            case Int(ENOENT):
                return "It was already removed."
            default:
                break
            }
        }
        return error.localizedDescription
    }
}
