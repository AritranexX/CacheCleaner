// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CacheCleaner",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "CacheCleanerCore", targets: ["CacheCleanerCore"]),
        .library(name: "CacheCleanerUI", targets: ["CacheCleanerUI"]),
        .executable(name: "CacheCleaner", targets: ["CacheCleaner"]),
        .executable(name: "CacheCleanerCoreChecks", targets: ["CacheCleanerCoreChecks"])
    ],
    targets: [
        .target(
            name: "CacheCleanerCore",
            path: "Sources/CacheCleanerCore"
        ),
        .target(
            name: "CacheCleanerUI",
            dependencies: ["CacheCleanerCore"],
            path: "Sources/CacheCleanerUI"
        ),
        .executableTarget(
            name: "CacheCleaner",
            dependencies: ["CacheCleanerUI", "CacheCleanerCore"],
            path: "Sources/CacheCleaner"
        ),
        .executableTarget(
            name: "CacheCleanerCoreChecks",
            dependencies: ["CacheCleanerCore"],
            path: "Checks/CacheCleanerCoreChecks"
        ),
        .executableTarget(
            name: "CacheCleanerSnapshots",
            dependencies: ["CacheCleanerUI", "CacheCleanerCore"],
            path: "Checks/CacheCleanerSnapshots"
        )
    ]
)
