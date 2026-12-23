import Foundation
import Darwin

private struct DiscoveryWork {
    let path: String
}

private struct MeasureWork {
    let candidateIndex: Int
    let dirPath: String
}

/// A small blocking work queue used by the scan workers. The queue knows when all work is done,
/// and wakes waiting workers when new folders are added or the scan is stopped.
private final class WorkQueue<Item> {
    private let condition = NSCondition()
    private var buffer: [Item] = []
    private var activeWorkers = 0
    private var finished = false
    private let isCancelled: () -> Bool

    init(isCancelled: @escaping () -> Bool) {
        self.isCancelled = isCancelled
    }

    func enqueue(_ newItems: [Item]) {
        guard !newItems.isEmpty else { return }
        condition.lock()
        if finished || isCancelled() {
            condition.unlock()
            return
        }
        buffer.append(contentsOf: newItems)
        condition.broadcast()
        condition.unlock()
    }

    func next() -> Item? {
        condition.lock()
        while true {
            if finished || isCancelled() {
                condition.unlock()
                return nil
            }
            if let item = buffer.popLast() {
                activeWorkers += 1
                condition.unlock()
                return item
            }
            if activeWorkers == 0 {
                finished = true
                condition.broadcast()
                condition.unlock()
                return nil
            }
            _ = condition.wait(until: Date().addingTimeInterval(0.05))
        }
    }

    func finish(_ item: Item) {
        condition.lock()
        activeWorkers -= 1
        if activeWorkers == 0 && buffer.isEmpty {
            finished = true
            condition.broadcast()
        }
        condition.unlock()
    }
}

private final class ScanAccumulator {
    private let lock = NSLock()
    private var directories = 0
    private var entries = 0
    private var inaccessible = 0
    private var candidates: [RawCacheCandidate] = []
    private var measured = 0
    private var currentPath: String

    init(initialPath: String) {
        self.currentPath = initialPath
    }

    func recordDirectoryVisit(_ path: String) {
        lock.lock()
        directories += 1
        currentPath = path
        lock.unlock()
    }

    func recordEntries(_ count: Int) {
        guard count > 0 else { return }
        lock.lock()
        entries += count
        lock.unlock()
    }

    func recordInaccessible() {
        lock.lock()
        inaccessible += 1
        lock.unlock()
    }

    func setCurrentPath(_ path: String) {
        lock.lock()
        currentPath = path
        lock.unlock()
    }

    func addCandidate(_ candidate: RawCacheCandidate) {
        lock.lock()
        candidates.append(candidate)
        lock.unlock()
    }

    var candidateCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return candidates.count
    }

    func candidatesSnapshot() -> [RawCacheCandidate] {
        lock.lock()
        defer { lock.unlock() }
        return candidates
    }

    func setMeasured(_ value: Int) {
        lock.lock()
        measured = value
        lock.unlock()
    }

    var measuredCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return measured
    }

    func progress(phase: ScanPhase, candidateCount: Int, measuredCount: Int? = nil) -> ScanProgress {
        lock.lock()
        defer { lock.unlock() }
        return ScanProgress(
            phase: phase,
            directoriesVisited: directories,
            entriesScanned: entries,
            inaccessibleCount: inaccessible,
            candidateCount: candidateCount,
            measuredCount: measuredCount ?? measured,
            currentPath: currentPath
        )
    }

    func summary(elapsed: TimeInterval, wasCancelled: Bool, candidatesConsidered: Int) -> ScanSummary {
        lock.lock()
        defer { lock.unlock() }
        return ScanSummary(
            directoriesScanned: directories,
            entriesScanned: entries,
            inaccessibleCount: inaccessible,
            elapsed: elapsed,
            wasCancelled: wasCancelled,
            candidatesConsidered: candidatesConsidered
        )
    }
}

/// Limits UI updates to about a dozen per second. Workers can otherwise report thousands of
/// folders per second, which would waste time redrawing instead of scanning.
private final class ProgressEmitter {
    private let lock = NSLock()
    private var lastEmission: TimeInterval = 0
    private let interval: TimeInterval
    private let handler: (ScanProgress) -> Void

    init(interval: TimeInterval = 0.075, handler: @escaping (ScanProgress) -> Void) {
        self.interval = interval
        self.handler = handler
    }

    func emit(_ makeProgress: @autoclosure () -> ScanProgress, force: Bool = false) {
        let now = Date().timeIntervalSinceReferenceDate
        lock.lock()
        if !force && now - lastEmission < interval {
            lock.unlock()
            return
        }
        lastEmission = now
        lock.unlock()
        handler(makeProgress())
    }
}

/// Tracks folder sizes for all candidates in parallel. Each folder is a separate unit of work, so
/// one huge cache can be measured by several workers at once.
private final class MeasureTracker {
    private let lock = NSLock()
    private var sizes: [Int64]
    private var remaining: [Int]
    private var measuredFlags: [Bool]
    private var measuredCount: Int

    init(sizes: [Int64], remaining: [Int], measuredFlags: [Bool], measuredCount: Int) {
        self.sizes = sizes
        self.remaining = remaining
        self.measuredFlags = measuredFlags
        self.measuredCount = measuredCount
    }

    /// Marks one folder as processed. Returns the new measured count when this finishes a
    /// candidate, otherwise nil.
    func complete(candidateIndex: Int, addedBytes: Int64, newSubdirectories: Int) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        sizes[candidateIndex] += addedBytes
        remaining[candidateIndex] += newSubdirectories - 1
        if remaining[candidateIndex] == 0 && !measuredFlags[candidateIndex] {
            measuredFlags[candidateIndex] = true
            measuredCount += 1
            return measuredCount
        }
        return nil
    }

    func snapshot() -> (sizes: [Int64], measuredFlags: [Bool]) {
        lock.lock()
        defer { lock.unlock() }
        return (sizes, measuredFlags)
    }
}

/// Finds and measures caches on the startup disk.
///
/// The scan has two phases:
/// 1. Discovery walks every accessible folder and collects cache candidates without summing
///    cache contents yet. It prunes cache roots, packages and duplicate system volumes.
/// 2. Measuring adds up real disk usage for each candidate, in parallel, and keeps items over
///    `rules.thresholdBytes`.
///
/// The scanner never follows symbolic links. A cache folder is cleared only after the user
/// confirms; the scanner itself changes nothing.
public struct DiskScanner: Sendable {
    public let rules: CacheRules

    public init(rules: CacheRules = CacheRules()) {
        self.rules = rules
    }

    public func scan(
        progress: @escaping (ScanProgress) -> Void = { _ in },
        isCancelled: @escaping () -> Bool = { false }
    ) -> ScanResult {
        let start = Date()
        let workerCount = max(2, min(8, ProcessInfo.processInfo.activeProcessorCount))
        let accumulator = ScanAccumulator(initialPath: rules.rootPath)
        let emitter = ProgressEmitter(handler: progress)

        emitter.emit(accumulator.progress(phase: .discovering, candidateCount: 0, measuredCount: 0), force: true)

        // Phase 1: discovery.
        let discoveryQueue = WorkQueue<DiscoveryWork>(isCancelled: isCancelled)
        discoveryQueue.enqueue([DiscoveryWork(path: rules.rootPath)])
        runWorkers(queue: discoveryQueue, count: workerCount) { work in
            self.processDiscovery(
                work,
                queue: discoveryQueue,
                accumulator: accumulator,
                emitter: emitter,
                isCancelled: isCancelled
            )
        }

        if isCancelled() {
            return cancelledResult(phase: .discovering, accumulator: accumulator, emitter: emitter, start: start)
        }

        emitter.emit(
            accumulator.progress(phase: .discovering, candidateCount: accumulator.candidateCount, measuredCount: 0),
            force: true
        )

        // Phase 2: measure each candidate.
        let rawCandidates = accumulator.candidatesSnapshot()
        let total = rawCandidates.count
        var sizes = [Int64](repeating: 0, count: total)
        var remaining = [Int](repeating: 0, count: total)
        var measuredFlags = [Bool](repeating: false, count: total)
        var initialWork: [MeasureWork] = []
        var fileCandidates = 0

        for (index, candidate) in rawCandidates.enumerated() {
            if candidate.isDirectory {
                remaining[index] = 1
                initialWork.append(MeasureWork(candidateIndex: index, dirPath: candidate.path))
            } else {
                sizes[index] = candidate.knownFileSize ?? 0
                measuredFlags[index] = true
                fileCandidates += 1
            }
        }

        let tracker = MeasureTracker(
            sizes: sizes,
            remaining: remaining,
            measuredFlags: measuredFlags,
            measuredCount: fileCandidates
        )
        accumulator.setMeasured(fileCandidates)
        emitter.emit(accumulator.progress(phase: .measuring, candidateCount: total, measuredCount: fileCandidates), force: true)

        if isCancelled() {
            return cancelledResult(phase: .measuring, accumulator: accumulator, emitter: emitter, start: start, considered: total)
        }

        if !initialWork.isEmpty {
            let measureQueue = WorkQueue<MeasureWork>(isCancelled: isCancelled)
            measureQueue.enqueue(initialWork)
            runWorkers(queue: measureQueue, count: workerCount) { work in
                self.processMeasurement(
                    work,
                    queue: measureQueue,
                    totalCandidates: total,
                    accumulator: accumulator,
                    tracker: tracker,
                    emitter: emitter,
                    isCancelled: isCancelled
                )
            }
        }

        if isCancelled() {
            return cancelledResult(phase: .measuring, accumulator: accumulator, emitter: emitter, start: start, considered: total)
        }

        let snapshot = tracker.snapshot()
        var items: [CacheItem] = []
        items.reserveCapacity(16)
        for (index, candidate) in rawCandidates.enumerated()
        where snapshot.measuredFlags[index] && snapshot.sizes[index] > rules.thresholdBytes {
            items.append(
                CacheItem(
                    path: candidate.path,
                    name: candidate.name,
                    parentPath: PathTools.dirname(candidate.path),
                    isDirectory: candidate.isDirectory,
                    sizeBytes: snapshot.sizes[index],
                    category: candidate.category
                )
            )
        }

        items.sort { lhs, rhs in
            if lhs.sizeBytes != rhs.sizeBytes { return lhs.sizeBytes > rhs.sizeBytes }
            return lhs.path.localizedStandardCompare(rhs.path) == .orderedAscending
        }

        accumulator.setMeasured(total)
        accumulator.setCurrentPath("")
        emitter.emit(accumulator.progress(phase: .measuring, candidateCount: total, measuredCount: total), force: true)

        return ScanResult(
            items: items,
            summary: accumulator.summary(
                elapsed: Date().timeIntervalSince(start),
                wasCancelled: false,
                candidatesConsidered: total
            )
        )
    }

    // MARK: - Discovery

    private func processDiscovery(
        _ work: DiscoveryWork,
        queue: WorkQueue<DiscoveryWork>,
        accumulator: ScanAccumulator,
        emitter: ProgressEmitter,
        isCancelled: () -> Bool
    ) {
        let directory = work.path
        autoreleasepool {
            accumulator.recordDirectoryVisit(directory)

            let names: [String]
            do {
                names = try FileManager.default.contentsOfDirectory(atPath: directory)
            } catch {
                if !isCancelled() { accumulator.recordInaccessible() }
                emitter.emit(accumulator.progress(phase: .discovering, candidateCount: accumulator.candidateCount, measuredCount: 0))
                return
            }
            accumulator.recordEntries(names.count)

            for name in names {
                if isCancelled() { break }
                let path = PathTools.join(directory, name)

                guard let info = lstatInfo(path) else {
                    let code = errno
                    if code == EACCES || code == EPERM { accumulator.recordInaccessible() }
                    continue
                }
                if info.isSymlink { continue }

                if info.isDirectory {
                    if rules.shouldSkipSubtree(path: path, name: name) { continue }

                    if rules.isTrashContainer(path: path) {
                        scanTrashContainer(path, accumulator: accumulator, isCancelled: isCancelled)
                        continue
                    }

                    if rules.isCacheContainer(path: path) {
                        scanCacheContainer(path, accumulator: accumulator, isCancelled: isCancelled)
                        continue
                    }

                    if rules.isWholeDirectoryCandidate(path: path, name: name) {
                        if rules.canPotentiallyRemove(path) {
                            accumulator.addCandidate(
                                RawCacheCandidate(
                                    path: path,
                                    name: name,
                                    isDirectory: true,
                                    category: rules.category(for: path),
                                    knownFileSize: nil
                                )
                            )
                        }
                        continue
                    }

                    queue.enqueue([DiscoveryWork(path: path)])
                } else if info.isRegularFile {
                    if rules.isEligibleStandaloneFile(path: path, name: name), rules.canPotentiallyRemove(path) {
                        accumulator.addCandidate(
                            RawCacheCandidate(
                                path: path,
                                name: name,
                                isDirectory: false,
                                category: rules.category(for: path),
                                knownFileSize: info.allocatedBytes
                            )
                        )
                    }
                }
            }

            emitter.emit(accumulator.progress(phase: .discovering, candidateCount: accumulator.candidateCount, measuredCount: 0))
        }
    }

    /// Lists the direct children of a cache container such as ~/Library/Caches or ~/.cache.
    /// The container itself is never offered for deletion, and its children are not searched
    /// again for nested caches.
    private func scanCacheContainer(
        _ container: String,
        accumulator: ScanAccumulator,
        isCancelled: () -> Bool
    ) {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: container)
        } catch {
            if !isCancelled() { accumulator.recordInaccessible() }
            return
        }
        accumulator.recordEntries(names.count)

        for name in names {
            if isCancelled() { break }
            let child = PathTools.join(container, name)
            guard let info = lstatInfo(child) else {
                let code = errno
                if code == EACCES || code == EPERM { accumulator.recordInaccessible() }
                continue
            }
            if info.isSymlink { continue }
            let isDirectory = info.isDirectory
            guard isDirectory || info.isRegularFile else { continue }
            guard rules.isEligibleContainerChild(parent: container, childPath: child, name: name, isDirectory: isDirectory),
                  rules.canPotentiallyRemove(child) else { continue }

            accumulator.addCandidate(
                RawCacheCandidate(
                    path: child,
                    name: name,
                    isDirectory: isDirectory,
                    category: rules.category(for: child),
                    knownFileSize: isDirectory ? nil : info.allocatedBytes
                )
            )
        }
    }

    /// Offers only top-level cache-named items that were already moved to Trash. Other trashed
    /// files are never touched.
    private func scanTrashContainer(
        _ container: String,
        accumulator: ScanAccumulator,
        isCancelled: () -> Bool
    ) {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: container)
        } catch {
            if !isCancelled() { accumulator.recordInaccessible() }
            return
        }
        accumulator.recordEntries(names.count)

        for name in names {
            if isCancelled() { break }
            let child = PathTools.join(container, name)
            guard let info = lstatInfo(child) else {
                let code = errno
                if code == EACCES || code == EPERM { accumulator.recordInaccessible() }
                continue
            }
            if info.isSymlink { continue }
            let isDirectory = info.isDirectory
            guard isDirectory || info.isRegularFile else { continue }
            guard rules.isEligibleTrashChild(path: child, name: name, isDirectory: isDirectory),
                  rules.canPotentiallyRemove(child) else { continue }

            accumulator.addCandidate(
                RawCacheCandidate(
                    path: child,
                    name: name,
                    isDirectory: isDirectory,
                    category: .trash,
                    knownFileSize: isDirectory ? nil : info.allocatedBytes
                )
            )
        }
    }

    // MARK: - Measuring

    private func processMeasurement(
        _ work: MeasureWork,
        queue: WorkQueue<MeasureWork>,
        totalCandidates: Int,
        accumulator: ScanAccumulator,
        tracker: MeasureTracker,
        emitter: ProgressEmitter,
        isCancelled: () -> Bool
    ) {
        let directory = work.dirPath
        autoreleasepool {
            accumulator.recordDirectoryVisit(directory)

            let names: [String]
            do {
                names = try FileManager.default.contentsOfDirectory(atPath: directory)
            } catch {
                if !isCancelled() { accumulator.recordInaccessible() }
                if let measured = tracker.complete(candidateIndex: work.candidateIndex, addedBytes: 0, newSubdirectories: 0) {
                    accumulator.setMeasured(measured)
                }
                emitter.emit(accumulator.progress(phase: .measuring, candidateCount: totalCandidates))
                return
            }
            accumulator.recordEntries(names.count)

            var localBytes: Int64 = 0
            var subdirectories: [String] = []

            for name in names {
                if isCancelled() { break }
                let child = PathTools.join(directory, name)
                guard let info = lstatInfo(child) else {
                    let code = errno
                    if code == EACCES || code == EPERM { accumulator.recordInaccessible() }
                    continue
                }
                if info.isRegularFile {
                    localBytes += info.allocatedBytes
                } else if info.isDirectory {
                    // Symbolic links are ignored on purpose: they are tiny, and following them
                    // could count other data or loop forever.
                    subdirectories.append(child)
                }
            }

            if let measured = tracker.complete(
                candidateIndex: work.candidateIndex,
                addedBytes: localBytes,
                newSubdirectories: subdirectories.count
            ) {
                accumulator.setMeasured(measured)
            }

            if !subdirectories.isEmpty && !isCancelled() {
                let nextWork = subdirectories.map { MeasureWork(candidateIndex: work.candidateIndex, dirPath: $0) }
                queue.enqueue(nextWork)
            }

            emitter.emit(accumulator.progress(phase: .measuring, candidateCount: totalCandidates))
        }
    }

    // MARK: - Helpers

    private func runWorkers<Item>(queue: WorkQueue<Item>, count: Int, body: @escaping (Item) -> Void) {
        let group = DispatchGroup()
        let workerCount = max(1, count)
        for _ in 0..<workerCount {
            DispatchQueue.global(qos: .userInitiated).async(group: group) {
                while let item = queue.next() {
                    autoreleasepool { body(item) }
                    queue.finish(item)
                }
            }
        }
        group.wait()
    }

    private func cancelledResult(
        phase: ScanPhase,
        accumulator: ScanAccumulator,
        emitter: ProgressEmitter,
        start: Date,
        considered: Int? = nil
    ) -> ScanResult {
        let candidateCount = considered ?? accumulator.candidateCount
        accumulator.setCurrentPath("")
        emitter.emit(
            accumulator.progress(phase: phase, candidateCount: candidateCount, measuredCount: accumulator.measuredCount),
            force: true
        )
        return ScanResult(
            items: [],
            summary: accumulator.summary(
                elapsed: Date().timeIntervalSince(start),
                wasCancelled: true,
                candidatesConsidered: candidateCount
            )
        )
    }
}
