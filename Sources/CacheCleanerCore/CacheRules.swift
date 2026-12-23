import Foundation
import Darwin

// POSIX constants used by lstat and access. Spelling them out keeps the checks readable and
// avoids any dependence on imported macro types.
private let fileTypeMask: mode_t = 0o170000
private let directoryType: mode_t = 0o040000
private let regularFileType: mode_t = 0o100000
private let symlinkType: mode_t = 0o120000
private let stickyBit: mode_t = 0o1000
private let writeAndExecute: Int32 = 0x2 | 0x1 // W_OK | X_OK

struct StatInfo {
    let mode: mode_t
    let uid: uid_t
    let size: Int64
    let blocks: Int64

    var isDirectory: Bool { (mode & fileTypeMask) == directoryType }
    var isRegularFile: Bool { (mode & fileTypeMask) == regularFileType }
    var isSymlink: Bool { (mode & fileTypeMask) == symlinkType }
    var isSticky: Bool { (mode & stickyBit) != 0 }

    /// Disk space really occupied by the item. Falls back to logical size on filesystems that
    /// report no blocks.
    var allocatedBytes: Int64 {
        let allocated = blocks * 512
        if allocated > 0 { return allocated }
        return max(0, size)
    }
}

func lstatInfo(_ path: String) -> StatInfo? {
    var info = stat()
    guard lstat(path, &info) == 0 else { return nil }
    return StatInfo(
        mode: info.st_mode,
        uid: info.st_uid,
        size: Int64(info.st_size),
        blocks: Int64(info.st_blocks)
    )
}

/// The safety rules. They decide what counts as a cache and what may never be touched.
///
/// Three layers protect the Mac:
/// 1. Discovery only accepts cache locations, never arbitrary folders with a promising name.
/// 2. Shared containers such as `~/Library/Caches` offer their direct children, not the container.
/// 3. Deletion re-checks the item, its parents, its type, and permissions right before removal.
public struct CacheRules: Sendable {
    public let homePath: String
    public let rootPath: String
    public let sharedCachesPath: String
    public let trashPath: String
    public let thresholdBytes: Int64

    /// The cutoff is 20 MB in Finder-style decimal units: 20,000,000 bytes on disk.
    public static let defaultThresholdBytes: Int64 = 20_000_000

    public init(
        homePath: String? = nil,
        rootPath: String = "/",
        thresholdBytes: Int64 = CacheRules.defaultThresholdBytes
    ) {
        let root = CacheRules.canonicalPath(rootPath)
        let home = CacheRules.canonicalPath(homePath ?? FileManager.default.homeDirectoryForCurrentUser.path)
        self.rootPath = root
        self.homePath = home
        self.sharedCachesPath = root == "/" ? "/Library/Caches" : root + "/Library/Caches"
        self.trashPath = home + "/.Trash"
        self.thresholdBytes = thresholdBytes
    }

    // MARK: - Protected locations

    private static let vcsNames: Set<String> = [".git", ".svn", ".hg"]

    /// Packages are apps, plugins, photo libraries and similar bundles. Their insides are code or
    /// user data, never cleanup targets.
    private static let packageExtensions: Set<String> = [
        "app", "framework", "bundle", "kext", "appex", "plugin", "xpc", "prefpane",
        "qlgenerator", "mdimporter", "saver", "service", "workflow", "action",
        "pkg", "mpkg", "dmg", "iso", "sparsebundle", "sparseimage",
        "photoslibrary", "photolibrary", "tvlibrary", "imovielibrary", "musiclibrary",
        "fcpbundle", "logicx", "band", "xcarchive", "xcodeproj", "xcworkspace", "playground"
    ]

    private static let systemDeniedPrefixes: [String] = [
        "/System", "/bin", "/sbin", "/usr", "/dev", "/cores", "/private",
        "/Library/Keychains", "/Library/Security", "/Library/Apple", "/Library/Frameworks",
        "/Library/Extensions", "/Library/LaunchDaemons", "/Library/LaunchAgents",
        "/Library/PrivilegedHelperTools", "/Library/SystemExtensions", "/Library/Developer",
        "/Applications", "/opt", "/pkg", "/Users/Shared"
    ]

    /// Home folders that hold credentials, messages, photos, cloud-only files and similar data.
    /// Nothing under these paths is ever offered for cleanup.
    private static let protectedHomePrefixes: [String] = [
        "/Library/Keychains", "/Library/Mail", "/Library/Messages", "/Library/Safari",
        "/Library/Photos", "/Library/Calendars", "/Library/Contacts", "/Library/Reminders",
        "/Library/Notes", "/Library/Accounts", "/Library/Cookies", "/Library/IdentityServices",
        "/Library/HomeKit", "/Library/Health", "/Library/Suggestions", "/Library/Metadata",
        "/Library/Biome", "/Library/Sharing", "/Library/CloudStorage", "/Library/Mobile Documents",
        "/Library/Application Support/AddressBook",
        "/Library/Application Support/CallHistoryDB",
        "/Library/Application Support/Knowledge",
        "/Library/Application Support/MobileSync",
        "/Library/Application Support/com.apple.TCC",
        "/Library/Application Support/CloudDocs",
        "/.ssh", "/.gnupg", "/.aws", "/.kube", "/.docker", "/.password-store",
        "/.config", "/.local/share", "/.Trash"
    ]

    public static func isAtOrBelow(_ path: String, _ prefix: String) -> Bool {
        path == prefix || path.hasPrefix(prefix + "/")
    }

    static func canonicalPath(_ raw: String) -> String {
        let expanded = (raw as NSString).expandingTildeInPath
        var path: String
        if let resolved = realpath(expanded, nil) {
            path = String(cString: resolved)
            free(resolved)
        } else {
            path = URL(fileURLWithPath: expanded).standardizedFileURL.path
        }
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        return path.isEmpty ? "/" : path
    }

    public func isInHome(_ path: String) -> Bool {
        path.hasPrefix(homePath + "/")
    }

    public func isProtectedHomePath(_ path: String) -> Bool {
        if path == homePath { return true }
        guard isInHome(path) else { return false }
        let relative = String(path.dropFirst(homePath.count))
        for prefix in CacheRules.protectedHomePrefixes where relative == prefix || relative.hasPrefix(prefix + "/") {
            return true
        }
        return false
    }

    public func isCloudPath(_ path: String) -> Bool {
        CacheRules.isAtOrBelow(path, homePath + "/Library/CloudStorage")
            || CacheRules.isAtOrBelow(path, homePath + "/Library/Mobile Documents")
    }

    public func isDeniedPrefix(_ path: String) -> Bool {
        // In tests and custom-root previews the whole tree lives under a temporary folder, so the
        // absolute system deny-list does not apply. In normal use rootPath is "/".
        guard rootPath == "/" else { return false }
        for prefix in CacheRules.systemDeniedPrefixes where CacheRules.isAtOrBelow(path, prefix) {
            return true
        }
        return false
    }

    static func isProtectedPackageName(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return !ext.isEmpty && packageExtensions.contains(ext)
    }

    /// True when the path itself, or any folder above it, is a package or source-control metadata.
    public func hasProtectedAncestor(_ path: String) -> Bool {
        for component in path.split(separator: "/") {
            let lower = String(component).lowercased()
            if CacheRules.vcsNames.contains(lower) { return true }
            if CacheRules.isProtectedPackageName(lower) { return true }
        }
        return false
    }

    /// Directories the discovery walk should not enter at all.
    public func shouldSkipSubtree(path: String, name: String) -> Bool {
        if rootPath == "/" {
            // System/Volumes/Data repeats the whole startup disk. /Volumes holds other disks.
            // /dev and /net are virtual filesystems.
            if ["/System/Volumes", "/Volumes", "/dev", "/net"].contains(path) { return true }
        }
        if path == homePath + "/Library/CloudStorage" || path == homePath + "/Library/Mobile Documents" {
            return true
        }
        let lower = name.lowercased()
        if CacheRules.vcsNames.contains(lower) { return true }
        if CacheRules.isProtectedPackageName(name) { return true }
        return false
    }

    // MARK: - Cache names

    private static func normalizedCacheName(_ name: String) -> String {
        String(name.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" })
    }

    /// A name that means "cache" in an app data or Trash folder: Cache, Caches, GPUCache,
    /// Code Cache, CacheStorage, Cache 2, and similar.
    public static func isStrongCacheName(_ name: String) -> Bool {
        let normalized = normalizedCacheName(name)
        guard !normalized.isEmpty else { return false }
        if normalized.hasSuffix("cache") || normalized.hasSuffix("caches") { return true }
        if ["cachestorage", "cacheddata", "cacheddatas", "cachestore"].contains(normalized) { return true }
        for prefix in ["cache", "caches"] where normalized.hasPrefix(prefix) {
            let rest = normalized.dropFirst(prefix.count)
            if !rest.isEmpty && rest.allSatisfy({ $0.isNumber }) { return true }
        }
        return false
    }

    static func isStandaloneCacheFileName(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.hasSuffix(".cache") { return true }
        return ["cache", "cache.db", "caches.db", "cache.sqlite", "cache.sqlite3"].contains(lower)
    }

    private static let devCacheSuffixes: [String] = [
        "/.gradle/caches", "/.yarn/cache", "/.next/cache", "/.turbo/cache", "/.angular/cache",
        "/.cargo/registry/cache", "/.bun/install/cache", "/CoreSimulator/Caches"
    ]

    private static let devExactNames: Set<String> = [
        "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".parcel-cache", "_cacache"
    ]

    /// Cache folders that are unmistakably generated, even in a projects folder.
    func isKnownDevCacheDirectory(path: String, name: String) -> Bool {
        let lower = name.lowercased()
        if lower == ".cache" || lower == "deriveddata" { return true }
        if CacheRules.devExactNames.contains(lower) { return true }
        for suffix in CacheRules.devCacheSuffixes where path.hasSuffix(suffix) { return true }
        return false
    }

    /// Places where a folder with a cache name is app data, not source code.
    func isInAppDataZone(_ path: String) -> Bool {
        if path.hasPrefix(homePath + "/Library/Application Support/") { return true }
        if path.hasPrefix(homePath + "/Library/Containers/")
            && path.contains("/Data/Library/Application Support/") { return true }
        if path.hasPrefix(homePath + "/Library/Group Containers/")
            && path.contains("/Library/Application Support/") { return true }
        return false
    }

    // MARK: - What is a cache?

    /// A folder that holds individual caches. The direct children are offered separately.
    public func isCacheContainer(path: String) -> Bool {
        if path == sharedCachesPath { return true }
        guard isInHome(path), !isProtectedHomePath(path), !isDeniedPrefix(path),
              !isCloudPath(path), !hasProtectedAncestor(path) else { return false }
        if path == homePath + "/.cache" || path == homePath + "/.caches" { return true }
        return path.hasSuffix("/Library/Caches")
    }

    public func isTrashContainer(path: String) -> Bool {
        path == trashPath
    }

    /// Any real child of a cache container is cache data, whatever its name.
    func isEligibleContainerChild(parent: String, childPath: String, name: String, isDirectory: Bool) -> Bool {
        guard isCacheContainer(path: parent), PathTools.dirname(childPath) == parent else { return false }
        if hasProtectedAncestor(childPath) { return false }
        if isDirectory && CacheRules.isProtectedPackageName(name) { return false }
        if parent == sharedCachesPath {
            return !isDeniedPrefix(childPath) && !isProtectedHomePath(childPath)
        }
        return isInHome(childPath)
            && !isProtectedHomePath(childPath)
            && !isDeniedPrefix(childPath)
            && !isCloudPath(childPath)
    }

    /// A cache-like item that was already moved to Trash. Only its top-level cache-named
    /// children are offered.
    func isEligibleTrashChild(path: String, name: String, isDirectory: Bool) -> Bool {
        guard isTrashContainer(path: PathTools.dirname(path)), !hasProtectedAncestor(path) else { return false }
        if isDirectory {
            return !CacheRules.isProtectedPackageName(name) && CacheRules.isStrongCacheName(name)
        }
        return CacheRules.isStandaloneCacheFileName(name)
    }

    /// A single file with a cache file name, outside a cache container.
    func isEligibleStandaloneFile(path: String, name: String) -> Bool {
        guard isInHome(path), !isProtectedHomePath(path), !isDeniedPrefix(path),
              !isCloudPath(path), !hasProtectedAncestor(path) else { return false }
        let lower = name.lowercased()
        if lower.hasSuffix(".cache") { return true }
        if ["cache.db", "caches.db", "cache.sqlite", "cache.sqlite3"].contains(lower) {
            return isInAppDataZone(path)
        }
        return false
    }

    /// A folder that is itself one cache: an app's Cache folder, DerivedData, .gradle/caches, etc.
    func isWholeDirectoryCandidate(path: String, name: String) -> Bool {
        guard isInHome(path), !isProtectedHomePath(path), !isDeniedPrefix(path),
              !isCloudPath(path), !hasProtectedAncestor(path) else { return false }
        if isCacheContainer(path: path) || isTrashContainer(path: path) { return false }
        if isKnownDevCacheDirectory(path: path, name: name) { return true }
        return isInAppDataZone(path) && CacheRules.isStrongCacheName(name)
    }

    // MARK: - Categories

    private static let developerCacheNames: Set<String> = [
        "homebrew", "pip", "uv", "ms-playwright", "npm", "yarn", "bun", "node-gyp",
        "go-build", "cocoapods", "org.swift.swiftpm", "com.apple.dt.xcode", "jetbrains"
    ]

    private static let developerAppSupportNames: Set<String> = [
        "code", "code - insiders", "vscodium", "cursor", "antigravity", "zed", "freebuff"
    ]

    private func libraryCachesChild(of path: String) -> String? {
        let lower = path.lowercased()
        let homePrefix = homePath.lowercased() + "/library/caches/"
        let sharedPrefix = sharedCachesPath.lowercased() + "/"
        var remainder: Substring?
        if lower.hasPrefix(homePrefix) {
            remainder = lower.dropFirst(homePrefix.count)
        } else if lower.hasPrefix(sharedPrefix) {
            remainder = lower.dropFirst(sharedPrefix.count)
        }
        guard let remainder else { return nil }
        return remainder.split(separator: "/").first.map(String.init)
    }

    public func isDeveloperPath(_ path: String) -> Bool {
        let lower = path.lowercased()
        let homeLower = homePath.lowercased()

        if let child = libraryCachesChild(of: path) {
            return CacheRules.developerCacheNames.contains(child) || child.hasPrefix("com.jetbrains.")
        }

        if isInHome(path) {
            // Caches in the home folder itself or in project folders are tool/developer caches.
            if !lower.hasPrefix(homeLower + "/library/") { return true }
            if lower.contains("/library/developer/") { return true }
            let appSupportPrefix = homeLower + "/library/application support/"
            if lower.hasPrefix(appSupportPrefix) {
                let child = lower.dropFirst(appSupportPrefix.count).split(separator: "/").first.map(String.init) ?? ""
                return CacheRules.developerAppSupportNames.contains(child)
            }
        }
        return false
    }

    public func category(for path: String) -> CacheCategory {
        if CacheRules.isAtOrBelow(path, trashPath) { return .trash }
        if isDeveloperPath(path) { return .developer }
        return .apps
    }

    // MARK: - Removal checks

    /// Checks that the current process can remove the item with normal user rights. Root-owned
    /// items in sticky folders such as /Library/Caches are not offered because they need an
    /// administrator password.
    public func canPotentiallyRemove(_ path: String) -> Bool {
        guard let item = lstatInfo(path) else { return false }
        let parent = PathTools.dirname(path)
        guard let parentInfo = lstatInfo(parent), parentInfo.isDirectory else { return false }

        let euid = geteuid()
        if euid == 0 { return true }
        guard access(parent, writeAndExecute) == 0 else { return false }

        if parentInfo.isSticky && item.uid != euid && parentInfo.uid != euid {
            return false
        }
        return true
    }

    private static func isLexicallySafe(_ path: String) -> Bool {
        guard path.hasPrefix("/"), path.count > 1, !path.hasSuffix("/"),
              !path.contains("\0"), !path.contains("//") else { return false }
        for component in path.split(separator: "/", omittingEmptySubsequences: false) {
            if component == "." || component == ".." { return false }
        }
        return true
    }

    /// Checked again right before deletion. Returns nil when removal is allowed, or a short
    /// human-readable reason when it is refused.
    public func deletionRefusal(for path: String, isDirectory: Bool) -> String? {
        guard CacheRules.isLexicallySafe(path) else { return "Skipped: unsafe path." }
        guard let info = lstatInfo(path) else { return "It was already removed." }
        if info.isSymlink { return "It changed into a link." }

        let dirNow = info.isDirectory
        guard dirNow == isDirectory else { return "It changed since the scan. Scan again." }
        if !dirNow && !info.isRegularFile { return "Skipped: not a regular file or folder." }

        let parent = PathTools.dirname(path)
        guard let resolvedCString = realpath(parent, nil) else { return "Its folder is no longer available." }
        defer { free(resolvedCString) }
        guard String(cString: resolvedCString) == parent else { return "Its folder location changed." }

        let name = PathTools.basename(path)

        // Caches that were already moved to Trash are removed straight from Trash.
        if isTrashContainer(path: parent) {
            guard isEligibleTrashChild(path: path, name: name, isDirectory: isDirectory) else {
                return "Skipped: not a cache."
            }
            guard canPotentiallyRemove(path) else { return "Permission denied." }
            return nil
        }

        // Direct children of cache containers, for example ~/Library/Caches/<name>.
        if isCacheContainer(path: parent) {
            guard isEligibleContainerChild(parent: parent, childPath: path, name: name, isDirectory: isDirectory) else {
                return "Skipped: not a cache."
            }
            guard canPotentiallyRemove(path) else { return "Permission denied." }
            return nil
        }

        // Everything else must be inside this user's home folder.
        guard isInHome(path), !isProtectedHomePath(path), !isDeniedPrefix(path), !isCloudPath(path) else {
            return "Skipped: protected location."
        }
        guard !isTrashContainer(path: path), !isCacheContainer(path: path) else {
            return "Cache containers are not erased directly."
        }
        guard !hasProtectedAncestor(path) else {
            return "Skipped: inside a protected package or source-control folder."
        }

        var allowed = false
        if isDirectory, isWholeDirectoryCandidate(path: path, name: name) {
            allowed = true
        } else if !isDirectory, isEligibleStandaloneFile(path: path, name: name) {
            allowed = true
        }
        guard allowed else { return "Skipped: not a cache location." }
        guard canPotentiallyRemove(path) else { return "Permission denied." }
        return nil
    }
}
