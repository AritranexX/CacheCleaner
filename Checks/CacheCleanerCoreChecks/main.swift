import Foundation
import Darwin
@testable import CacheCleanerCore

// A dependency-free check runner. The macOS Command Line Tools include Swift and SwiftUI but not
// XCTest, so the safety checks live in this small executable instead.

private var checksRun = 0
private var failures: [String] = []

private func check(_ condition: Bool, _ message: String, line: Int = #line) {
    checksRun += 1
    if !condition { failures.append("line \(line): \(message)") }
}

private func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", line: Int = #line) {
    checksRun += 1
    if actual != expected {
        failures.append("line \(line): \(message.isEmpty ? "values differ" : message) — got \(actual), expected \(expected)")
    }
}

private func checkNotNil<T>(_ value: T?, _ message: String, line: Int = #line) {
    checksRun += 1
    if value == nil { failures.append("line \(line): \(message)") }
}

private final class Fixture {
    let overLimit = 21_000_000
    let justUnderLimit = 19_500_000
    let small = 2_000_000

    let root: URL
    let home: URL
    let rules: CacheRules
    private let fm = FileManager.default

    init() throws {
        let rawBase = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("CacheCleanerChecks-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: rawBase, withIntermediateDirectories: true)
        // realpath resolves /var to /private/var so the fixture matches what deletion sees.
        let canonicalBase = URL(fileURLWithPath: CacheRules.canonicalPath(rawBase.path), isDirectory: true)
        root = canonicalBase
        home = canonicalBase.appendingPathComponent("Users/tester", isDirectory: true)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        rules = CacheRules(homePath: home.path, rootPath: canonicalBase.path)
    }

    deinit {
        try? fm.removeItem(at: root)
    }

    func homeURL(_ relative: String) -> URL {
        home.appendingPathComponent(relative)
    }

    func writeFile(_ url: URL, bytes: Int) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard fm.createFile(atPath: url.path, contents: nil) else {
            throw NSError(domain: "checks", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not create \(url.path)"])
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        let chunk = Data(repeating: 0x5A, count: 1_000_000)
        var remaining = bytes
        while remaining > 0 {
            let n = min(remaining, chunk.count)
            try handle.write(contentsOf: chunk.prefix(n))
            remaining -= n
        }
        try handle.synchronize()
    }

    @discardableResult
    func homeFile(_ relative: String, bytes: Int) throws -> URL {
        let url = homeURL(relative)
        try writeFile(url, bytes: bytes)
        return url
    }

    @discardableResult
    func rootFile(_ relative: String, bytes: Int) throws -> URL {
        let url = root.appendingPathComponent(relative)
        try writeFile(url, bytes: bytes)
        return url
    }
}

// MARK: - Discovery and sizing

private func testScanFindsOnlyCachesOverLimitAcrossSafeLocations() throws {
    let f = try Fixture()

    // Valid cache locations.
    try f.homeFile("Library/Caches/com.example.big/payload.bin", bytes: f.overLimit)
    try f.homeFile("Library/Application Support/Demo/Cache/data.bin", bytes: f.overLimit)
    try f.homeFile("Library/Application Support/Demo/Code Cache/data.bin", bytes: f.overLimit)
    try f.homeFile("Projects/app/data.cache", bytes: f.overLimit)
    try f.homeFile("Projects/app/.cache/blob", bytes: f.overLimit)
    try f.homeFile("Projects/app/node_modules/.cache/blob", bytes: f.overLimit)
    try f.homeFile(".npm/_cacache/content/blob", bytes: f.overLimit)
    try f.homeFile(".gradle/caches/modules-2/blob", bytes: f.overLimit)
    try f.homeFile("Library/Developer/Xcode/DerivedData/Project/blob", bytes: f.overLimit)
    try f.homeFile("Library/Developer/CoreSimulator/Caches/com.example.device/blob", bytes: f.overLimit)
    try f.homeFile(".Trash/Cache/blob", bytes: f.overLimit)
    try f.homeFile(".Trash/Cache 2/blob", bytes: f.overLimit)
    try f.homeFile(".Trash/archive.cache", bytes: f.overLimit)
    try f.homeFile("Library/Containers/com.example.sandbox/Data/Library/Caches/com.example.sandbox/blob", bytes: f.overLimit)
    try f.homeFile("Library/Group Containers/group.example.shared/Library/Caches/sharedchild/blob", bytes: f.overLimit)
    try f.homeFile("Projects/site/.next/cache/blob", bytes: f.overLimit)
    try f.homeFile(".cache/uv/blob", bytes: f.overLimit)
    try f.rootFile("Library/Caches/com.shared.big/blob", bytes: f.overLimit)

    // Below the cutoff.
    try f.homeFile("Library/Caches/com.example.small/payload.bin", bytes: f.small)
    try f.homeFile("Library/Caches/com.example.under/payload.bin", bytes: f.justUnderLimit)
    try f.homeFile(".cache/tiny/file.bin", bytes: f.small)

    // Not caches, user data, protected folders and app bundles.
    try f.homeFile("Library/Application Support/Demo/Other/blob.bin", bytes: f.overLimit)
    try f.homeFile("Projects/app/src/Cache/keep.txt", bytes: f.overLimit)
    try f.homeFile("Projects/app/node_modules/pkg/Cache/keep.txt", bytes: f.overLimit)
    try f.homeFile("Library/Mobile Documents/com~apple~CloudDocs/note.cache", bytes: f.overLimit)
    try f.homeFile("Library/Keychains/keychain.cache", bytes: f.overLimit)
    try f.homeFile(".Trash/VeryImportant.dat", bytes: f.overLimit)
    try f.rootFile("Applications/Fake.app/Contents/Resources/Cache/blob", bytes: f.overLimit)

    let result = DiskScanner(rules: f.rules).scan()

    let expected: Set<String> = [
        f.homeURL("Library/Caches/com.example.big").path,
        f.homeURL("Library/Application Support/Demo/Cache").path,
        f.homeURL("Library/Application Support/Demo/Code Cache").path,
        f.homeURL("Projects/app/data.cache").path,
        f.homeURL("Projects/app/.cache").path,
        f.homeURL("Projects/app/node_modules/.cache").path,
        f.homeURL(".npm/_cacache").path,
        f.homeURL(".gradle/caches").path,
        f.homeURL("Library/Developer/Xcode/DerivedData").path,
        f.homeURL("Library/Developer/CoreSimulator/Caches").path,
        f.homeURL(".Trash/Cache").path,
        f.homeURL(".Trash/Cache 2").path,
        f.homeURL(".Trash/archive.cache").path,
        f.homeURL("Library/Containers/com.example.sandbox/Data/Library/Caches/com.example.sandbox").path,
        f.homeURL("Library/Group Containers/group.example.shared/Library/Caches/sharedchild").path,
        f.homeURL("Projects/site/.next/cache").path,
        f.homeURL(".cache/uv").path,
        f.root.appendingPathComponent("Library/Caches/com.shared.big").path
    ]

    let found = Set(result.items.map(\.path))
    let missing = expected.subtracting(found).sorted()
    let extra = found.subtracting(expected).sorted()
    if !missing.isEmpty || !extra.isEmpty {
        check(false, "Candidate mismatch. Missing: \(missing). Extra: \(extra)")
    } else {
        check(true, "candidate set matches")
    }
    checkEqual(result.items.count, expected.count, "candidate count")
    check(!result.summary.wasCancelled, "scan should complete")
    checkEqual(result.summary.candidatesConsidered, 21, "measured candidate count")
    check(result.summary.directoriesScanned > 0, "should visit folders")

    let sizes = result.items.map(\.sizeBytes)
    checkEqual(sizes, sizes.sorted(by: >), "items sorted largest first")
    check(result.items.allSatisfy { $0.sizeBytes > CacheRules.defaultThresholdBytes }, "all items over threshold")

    let byPath = Dictionary(uniqueKeysWithValues: result.items.map { ($0.path, $0) })
    check(byPath[f.homeURL("Library/Caches/com.example.big").path]?.isDirectory == true, "grouped cache is a folder row")
    checkEqual(byPath[f.homeURL("Library/Caches/com.example.big").path]?.name, "com.example.big", "grouped name")
    checkEqual(byPath[f.homeURL("Library/Application Support/Demo/Cache").path]?.category, .apps, "app cache category")
    check(byPath[f.homeURL("Projects/app/data.cache").path]?.isDirectory == false, "cache file stays a file row")
    checkEqual(byPath[f.homeURL("Projects/app/.cache").path]?.category, .developer, "project cache category")
    checkEqual(byPath[f.homeURL(".gradle/caches").path]?.category, .developer, "gradle category")
    checkEqual(byPath[f.homeURL(".npm/_cacache").path]?.category, .developer, "npm category")
    checkEqual(byPath[f.homeURL("Library/Developer/Xcode/DerivedData").path]?.category, .developer, "DerivedData category")
    checkEqual(byPath[f.homeURL("Library/Developer/CoreSimulator/Caches").path]?.category, .developer, "simulator category")
    checkEqual(byPath[f.homeURL(".cache/uv").path]?.category, .developer, "uv category")
    checkEqual(byPath[f.homeURL(".Trash/Cache").path]?.category, .trash, "Trash category")
    checkEqual(byPath[f.homeURL(".Trash/Cache 2").path]?.category, .trash, "renamed Trash cache category")
    check(byPath[f.homeURL(".Trash/archive.cache").path]?.isDirectory == false, "trashed cache file")
    checkEqual(byPath[f.root.appendingPathComponent("Library/Caches/com.shared.big").path]?.category, .apps, "shared cache category")
    checkEqual(byPath[f.homeURL("Library/Containers/com.example.sandbox/Data/Library/Caches/com.example.sandbox").path]?.category, .apps, "container cache category")
    checkEqual(byPath[f.homeURL("Library/Group Containers/group.example.shared/Library/Caches/sharedchild").path]?.category, .apps, "group cache category")

    // Containers themselves are never listed.
    check(!found.contains(f.homeURL("Library/Caches").path), "cache container not listed")
    check(!found.contains(f.homeURL(".cache").path), "dot cache container not listed")
}

private func testProgressAndCancellation() throws {
    let f = try Fixture()
    try f.homeFile("Library/Caches/com.example.big/payload.bin", bytes: f.overLimit)

    final class ProgressBox {
        private let lock = NSLock()
        private var values: [ScanProgress] = []
        func add(_ p: ScanProgress) { lock.lock(); values.append(p); lock.unlock() }
        var all: [ScanProgress] { lock.lock(); defer { lock.unlock() }; return values }
    }

    let box = ProgressBox()
    let result = DiskScanner(rules: f.rules).scan(progress: { box.add($0) })
    check(!result.items.isEmpty, "progress test should find a cache")
    let progress = box.all
    check(!progress.isEmpty, "progress should be reported")
    checkEqual(progress.first?.phase, .discovering, "first phase")
    checkEqual(progress.last?.phase, .measuring, "last phase")
    checkEqual(progress.last?.measuredCount, progress.last?.candidateCount, "all candidates measured at the end")
    check(progress.contains { $0.phase == .discovering && $0.candidateCount >= 1 }, "discovery reports candidates")

    let token = ScanToken()
    token.cancel()
    let cancelled = DiskScanner(rules: f.rules).scan(isCancelled: { token.isCancelled })
    check(cancelled.items.isEmpty, "cancelled scan returns no items")
    check(cancelled.summary.wasCancelled, "cancelled scan is marked cancelled")
}

// MARK: - Permanent deletion and safety checks

private func testDeleteRemovesCachesPermanentlyAndNeverTouchesOtherFiles() throws {
    let f = try Fixture()
    let fm = FileManager.default

    try f.homeFile("Library/Caches/com.test.big/blob.bin", bytes: f.overLimit)
    try f.homeFile(".Trash/Cache/old.bin", bytes: f.overLimit)
    try f.homeFile("Projects/app/data.cache", bytes: f.overLimit)
    try f.homeFile("Library/Keychains/keychain.cache", bytes: f.overLimit)
    try f.homeFile("Projects/app/src/Cache/keep.txt", bytes: f.overLimit)
    try f.homeFile(".Trash/VeryImportant.dat", bytes: f.small)
    try f.homeFile("Library/Caches/com.test.small/tiny.bin", bytes: f.small)

    let result = DiskScanner(rules: f.rules).scan()
    let expected: Set<String> = [
        f.homeURL("Library/Caches/com.test.big").path,
        f.homeURL(".Trash/Cache").path,
        f.homeURL("Projects/app/data.cache").path
    ]
    checkEqual(Set(result.items.map(\.path)), expected, "scan targets before deletion")

    let report = CacheDeleter(rules: f.rules).delete(result.items)
    check(report.failed.isEmpty, "no delete failures expected: \(report.failed)")
    checkEqual(Set(report.succeeded), expected, "deleted paths")
    checkEqual(report.freedBytes, result.items.reduce(0) { $0 + $1.sizeBytes }, "freed bytes")

    for path in expected {
        check(!fm.fileExists(atPath: path), "expected permanent removal: \(path)")
    }
    check(fm.fileExists(atPath: f.homeURL("Library/Keychains/keychain.cache").path), "keychain-ish file survives")
    check(fm.fileExists(atPath: f.homeURL("Projects/app/src/Cache/keep.txt").path), "source-like Cache folder survives")
    check(fm.fileExists(atPath: f.homeURL(".Trash/VeryImportant.dat").path), "non-cache trashed file survives")
    check(fm.fileExists(atPath: f.homeURL("Library/Caches/com.test.small/tiny.bin").path), "small cache survives")

    // Things that look like caches but are not safe targets.
    let ineligible: [(String, Bool)] = [
        (f.homeURL("Projects/app/src/Cache").path, true),
        (f.homeURL("Library/Keychains/keychain.cache").path, false),
        (f.homeURL("Library/Caches").path, true),
        (f.homeURL(".cache").path, true),
        (f.homeURL(".Trash").path, true),
        (f.homeURL(".Trash/VeryImportant.dat").path, false),
        ("/System/Library/Caches/com.example", true),
        ("/Applications/Fake.app/Contents/Resources/Cache", true),
        (f.homeURL("Library/Caches/../Library/Keychains/keychain.cache").path, false)
    ]

    for (path, isDirectory) in ineligible {
        checkNotNil(f.rules.deletionRefusal(for: path, isDirectory: isDirectory), "should refuse \(path)")
        let item = CacheItem(path: path, isDirectory: isDirectory, sizeBytes: 1, category: .apps)
        let blocked = CacheDeleter(rules: f.rules).delete([item])
        check(blocked.succeeded.isEmpty, "must not delete \(path)")
        checkEqual(blocked.failed.count, 1, "one refusal for \(path)")
        checkEqual(blocked.freedBytes, 0, "no freed bytes for \(path)")
    }

    check(fm.fileExists(atPath: f.homeURL("Projects/app/src/Cache/keep.txt").path), "source file still exists")
    check(fm.fileExists(atPath: f.homeURL("Library/Keychains/keychain.cache").path), "protected file still exists")
    check(fm.fileExists(atPath: f.homeURL(".Trash/VeryImportant.dat").path), "trashed data still exists")
    check(fm.fileExists(atPath: f.homeURL("Library/Caches/com.test.small/tiny.bin").path), "small cache still exists")
}

private func testDeleteRefusesItemReplacedBySymlink() throws {
    let f = try Fixture()
    let fm = FileManager.default
    let important = try f.homeFile("Documents/important.txt", bytes: 1024)
    try f.homeFile(".cache/tool/blob.bin", bytes: f.overLimit)

    let result = DiskScanner(rules: f.rules).scan()
    guard let item = result.items.first(where: { $0.path == f.homeURL(".cache/tool").path }) else {
        return check(false, "expected the tool cache to be found")
    }

    try fm.removeItem(atPath: item.path)
    try fm.createSymbolicLink(atPath: item.path, withDestinationPath: important.deletingLastPathComponent().path)

    checkNotNil(f.rules.deletionRefusal(for: item.path, isDirectory: true), "symlink target should be refused")
    let report = CacheDeleter(rules: f.rules).delete([item])
    check(report.succeeded.isEmpty, "symlink delete blocked")
    checkEqual(report.failed.count, 1, "one symlink refusal")
    check(fm.fileExists(atPath: important.path), "symlink destination survives")
}

private func testDeleteRefusesWhenParentFolderIsSwappedForSymlink() throws {
    let f = try Fixture()
    let fm = FileManager.default
    let scannedFile = try f.homeFile("Projects/app/data.cache", bytes: f.overLimit)
    let importantDirectory = f.root.appendingPathComponent("elsewhere", isDirectory: true)
    let importantFile = importantDirectory.appendingPathComponent("data.cache")
    try f.writeFile(importantFile, bytes: 2048)

    let result = DiskScanner(rules: f.rules).scan()
    guard let item = result.items.first(where: { $0.path == scannedFile.path }) else {
        return check(false, "expected the cache file to be found")
    }

    let projectDirectory = scannedFile.deletingLastPathComponent()
    try fm.moveItem(at: projectDirectory, to: f.homeURL("Projects/app-real"))
    try fm.createSymbolicLink(atPath: projectDirectory.path, withDestinationPath: importantDirectory.path)

    checkNotNil(f.rules.deletionRefusal(for: item.path, isDirectory: false), "swapped parent should be refused")
    let report = CacheDeleter(rules: f.rules).delete([item])
    check(report.succeeded.isEmpty, "delete through swapped parent blocked")
    checkEqual(report.failed.count, 1, "one swapped-parent refusal")
    check(fm.fileExists(atPath: importantFile.path), "file behind swapped parent survives")
}

private func testDeletionOfStandaloneCacheFileInTrash() throws {
    let f = try Fixture()
    let fm = FileManager.default
    let archive = try f.homeFile(".Trash/archive.cache", bytes: f.overLimit)
    let result = DiskScanner(rules: f.rules).scan()
    let items = result.items.filter { $0.path == archive.path }
    checkEqual(items.count, 1, "trashed cache file found")
    checkEqual(items.first?.category, .trash, "trashed cache file category")
    let report = CacheDeleter(rules: f.rules).delete(items)
    check(report.failed.isEmpty, "trashed cache file erased: \(report.failed)")
    check(!fm.fileExists(atPath: archive.path), "trashed cache file removed")
    checkEqual(report.freedBytes, items.first?.sizeBytes, "trashed cache file freed bytes")
}

// MARK: - Runner

let suite: [(String, () throws -> Void)] = [
    ("finds only caches over the limit across safe locations", testScanFindsOnlyCachesOverLimitAcrossSafeLocations),
    ("reports progress and honours cancellation", testProgressAndCancellation),
    ("erases caches permanently and protects other files", testDeleteRemovesCachesPermanentlyAndNeverTouchesOtherFiles),
    ("refuses an item replaced by a symlink", testDeleteRefusesItemReplacedBySymlink),
    ("refuses a swapped parent folder", testDeleteRefusesWhenParentFolderIsSwappedForSymlink),
    ("erases a standalone cache file in Trash", testDeletionOfStandaloneCacheFileInTrash)
]

print("CacheCleaner core checks")
for (name, body) in suite {
    let before = failures.count
    do {
        try body()
    } catch {
        failures.append("\(name) threw: \(error)")
    }
    let ok = failures.count == before
    print("  \(ok ? "ok  " : "FAIL") \(name)")
}

print("\n\(checksRun) checks, \(failures.count) failure(s)")
if !failures.isEmpty {
    for failure in failures { print("  - \(failure)") }
    exit(1)
}
print("All core checks passed.")
exit(0)
