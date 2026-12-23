import Foundation
import SwiftUI
import AppKit
@testable import CacheCleanerUI
import CacheCleanerCore

// Renders the real app views offscreen to PNG/JPEG files. This checks layout without needing
// Screen Recording permission and does not touch any real cache or the user's screen.
// Usage: swift run CacheCleanerSnapshots /path/to/output-folder

@main
struct SnapshotMain {
    // Keep offscreen windows alive. Releasing AppKit windows while an async-main task drains its
    // autorelease pool can crash the preview tool after the image has already been written.
    @MainActor private static var retainedWindows: [NSWindow] = []

    static func main() async {
        setenv("CACHECLEANER_NO_AUTOSCAN", "1", 1)

        await MainActor.run {
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            app.appearance = NSAppearance(named: .darkAqua)
        }

        let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/cachecleaner-snapshots"
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

        let home = await MainActor.run { FileManager.default.homeDirectoryForCurrentUser.path }
        let model = await MainActor.run { AppModel(rules: CacheRules(homePath: home)) }
        let data = FixtureData(home: home)

        do {
            try await render(model: model, name: "01-results", outDir: outDir) { model in
                model.setSnapshotState(
                    items: data.items,
                    progress: data.finishedProgress,
                    scanSummary: data.summary,
                    hasCompletedScan: true,
                    accessGranted: false
                )
            }

            try await render(model: model, name: "02-scanning-discovering", outDir: outDir) { model in
                model.setSnapshotState(
                    isScanning: true,
                    progress: ScanProgress(
                        phase: .discovering,
                        directoriesVisited: 48_216,
                        entriesScanned: 312_408,
                        inaccessibleCount: 4,
                        candidateCount: 21,
                        measuredCount: 0,
                        currentPath: data.home + "/Library/Application Support/Code/User/workspaceStorage/9f2c41c6a7b3/state"
                    ),
                    accessGranted: false
                )
            }

            try await render(model: model, name: "03-scanning-measuring", outDir: outDir) { model in
                model.setSnapshotState(
                    isScanning: true,
                    progress: ScanProgress(
                        phase: .measuring,
                        directoriesVisited: 190_443,
                        entriesScanned: 1_208_915,
                        inaccessibleCount: 21,
                        candidateCount: 47,
                        measuredCount: 29,
                        currentPath: data.home + "/Library/Containers/com.example.browser/Data/Library/Caches/com.example.browser/Default/Cache/Cache_Data"
                    ),
                    accessGranted: false
                )
            }

            try await render(model: model, name: "04-idle", outDir: outDir) { model in
                model.setSnapshotState(
                    progress: ScanProgress(
                        phase: .discovering,
                        directoriesVisited: 0,
                        entriesScanned: 0,
                        inaccessibleCount: 0,
                        candidateCount: 0,
                        measuredCount: 0,
                        currentPath: data.home
                    ),
                    accessGranted: false
                )
            }

            try await render(model: model, name: "05-all-clear", outDir: outDir) { model in
                model.setSnapshotState(
                    progress: data.finishedProgress,
                    scanSummary: data.summary,
                    hasCompletedScan: true,
                    accessGranted: true,
                    lastFreedBytes: 14_030_000_000
                )
            }

            try await render(model: model, name: "06-stopped", outDir: outDir) { model in
                model.setSnapshotState(
                    progress: ScanProgress(
                        phase: .discovering,
                        directoriesVisited: 44_210,
                        entriesScanned: 310_402,
                        inaccessibleCount: 2,
                        candidateCount: 12,
                        measuredCount: 0,
                        currentPath: ""
                    ),
                    scanSummary: ScanSummary(
                        directoriesScanned: 44_210,
                        entriesScanned: 310_402,
                        inaccessibleCount: 2,
                        elapsed: 1.8,
                        wasCancelled: true,
                        candidatesConsidered: 12
                    ),
                    lastAttemptWasCancelled: true,
                    accessGranted: false
                )
            }

            try await render(model: model, name: "07-no-matches", outDir: outDir) { model in
                model.setSnapshotState(
                    items: data.items,
                    progress: data.finishedProgress,
                    scanSummary: data.summary,
                    hasCompletedScan: true,
                    searchText: "firefox",
                    accessGranted: false
                )
            }

            try await render(model: model, name: "08-deleting", outDir: outDir) { model in
                model.setSnapshotState(
                    items: data.items,
                    isDeleting: true,
                    progress: data.finishedProgress,
                    scanSummary: data.summary,
                    hasCompletedScan: true,
                    accessGranted: false,
                    deletingCount: data.items.count,
                    deletingBytes: data.totalBytes
                )
            }

            try await render(model: model, name: "09-selection", outDir: outDir) { model in
                let keep = Set(data.items.prefix(6).map(\.id))
                model.setSnapshotState(
                    items: data.items,
                    selectedIDs: keep,
                    progress: data.finishedProgress,
                    scanSummary: data.summary,
                    hasCompletedScan: true,
                    filter: .developer,
                    accessGranted: false
                )
            }
        } catch {
            fputs("Snapshot error: \(error)\n", stderr)
            exit(1)
        }
    }

    @MainActor
    private static func render(
        model: AppModel,
        name: String,
        outDir: String,
        configure: (AppModel) -> Void
    ) async throws {
        let size = NSSize(width: 1240, height: 820)
        let root = ContentView()
            .environmentObject(model)
            .frame(width: size.width, height: size.height)
            .preferredColorScheme(.dark)

        // Host the real SwiftUI hierarchy in a borderless window that is never ordered on screen.
        // This renders native controls (search field, spinner) and lazy rows exactly as the app does.
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.appearance = NSAppearance(named: .darkAqua)

        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.isOpaque = true
        window.contentView = hosting
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))

        configure(model)

        // Give SwiftUI a few run-loop turns to publish the state and lay out lazy content.
        try await Task.sleep(nanoseconds: 350_000_000)
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()
        try await Task.sleep(nanoseconds: 120_000_000)
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()

        guard hosting.bounds.width > 0,
              let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw SnapshotError.renderFailed(name)
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)

        guard let png = rep.representation(using: .png, properties: [:]),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86]) else {
            throw SnapshotError.encodeFailed(name)
        }

        let pngURL = URL(fileURLWithPath: outDir).appendingPathComponent(name + ".png")
        let jpgURL = URL(fileURLWithPath: outDir).appendingPathComponent(name + ".jpg")
        try png.write(to: pngURL)
        try jpeg.write(to: jpgURL)
        print("wrote \(name): \(rep.pixelsWide)x\(rep.pixelsHigh), png \(png.count / 1024) KB, jpg \(jpeg.count / 1024) KB")
        fflush(stdout)

        retainedWindows.append(window)
    }
}

private enum SnapshotError: Error, CustomStringConvertible {
    case renderFailed(String)
    case encodeFailed(String)

    var description: String {
        switch self {
        case .renderFailed(let name): return "ImageRenderer returned no image for \(name)"
        case .encodeFailed(let name): return "Could not encode image for \(name)"
        }
    }
}

private struct FixtureData {
    let home: String
    let items: [CacheItem]
    let summary: ScanSummary
    let finishedProgress: ScanProgress

    init(home: String) {
        self.home = home
        let gb: Int64 = 1_000_000_000
        let mb: Int64 = 1_000_000
        let raw: [(String, String, Int64, Bool, CacheCategory)] = [
            ("caches", ".gradle", Int64(7.92 * Double(gb)), true, .developer),
            ("com.example.browser", "Library/Caches", Int64(2.148 * Double(gb)), true, .apps),
            ("_cacache", ".npm", Int64(1.304 * Double(gb)), true, .developer),
            ("Cache", "Library/Application Support/Code", Int64(889 * mb), true, .developer),
            ("ms-playwright", "Library/Caches", Int64(823 * mb), true, .developer),
            ("ru.keepcoder.Telegram", "Library/Caches", Int64(747 * mb), true, .apps),
            ("CachedData", "Library/Application Support/Code", Int64(566 * mb), true, .developer),
            ("@codebufffreebuff-desktop-updater", "Library/Caches", Int64(434 * mb), true, .apps),
            ("Homebrew", "Library/Caches", Int64(410 * mb), true, .developer),
            ("Cache", ".Trash", Int64(129 * mb), true, .trash),
            ("Cache", "Library/Application Support/Canva", Int64(114 * mb), true, .apps),
            ("Code Cache", "Library/Application Support/Canva", Int64(95.5 * Double(mb)), true, .apps),
            ("cache", "Projects/portfolio/.next", Int64(71.1 * Double(mb)), true, .developer),
            ("Cache", "Library/Application Support/discord", Int64(52.2 * Double(mb)), true, .apps),
            ("data.cache", "Projects/shop", Int64(37.4 * Double(mb)), false, .developer)
        ]

        items = raw.map { name, parentRelative, size, isDirectory, category in
            let parent = parentRelative == "/Library/Caches" ? parentRelative : home + "/" + parentRelative
            return CacheItem(
                path: parent + "/" + name,
                name: name,
                parentPath: parent,
                isDirectory: isDirectory,
                sizeBytes: size,
                category: category
            )
        }
        .sorted { $0.sizeBytes > $1.sizeBytes }

        summary = ScanSummary(
            directoriesScanned: 196_482,
            entriesScanned: 1_428_760,
            inaccessibleCount: 23,
            elapsed: 8.7,
            wasCancelled: false,
            candidatesConsidered: 47
        )
        finishedProgress = ScanProgress(
            phase: .measuring,
            directoriesVisited: 196_482,
            entriesScanned: 1_428_760,
            inaccessibleCount: 23,
            candidateCount: 47,
            measuredCount: 47,
            currentPath: ""
        )
    }

    var totalBytes: Int64 {
        items.reduce(0) { $0 + $1.sizeBytes }
    }
}
