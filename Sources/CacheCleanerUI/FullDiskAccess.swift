import Foundation

/// Checks whether macOS lets this app read the folders it normally protects. No permission is
/// requested here; the sidebar only reports the current state and links to System Settings.
enum FullDiskAccess {
    static func isGranted(homePath: String) -> Bool {
        let fileManager = FileManager.default
        let probes = [
            homePath + "/Library/Mail",
            homePath + "/Library/Messages",
            homePath + "/Library/Safari",
            homePath + "/Library/Application Support/com.apple.TCC"
        ]

        for path in probes {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
                continue
            }
            if (try? fileManager.contentsOfDirectory(atPath: path)) != nil {
                return true
            }
        }
        return false
    }
}
