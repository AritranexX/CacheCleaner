import SwiftUI
import AppKit
import CacheCleanerUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct CacheCleanerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("CacheCleaner", id: "main") {
            ContentView()
                .environmentObject(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1240, height: 820)
        .defaultPosition(.center)
        .commands {
            CommandMenu("Clean") {
                Button("Scan Now") {
                    model.startScan()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.isScanning || model.isDeleting)

                Button("Stop Scan") {
                    model.cancelScan()
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!model.isScanning || model.isStopping)

                Divider()

                Button("Erase Selected…") {
                    model.requestErase()
                }
                .disabled(model.selectedCount == 0 || model.isScanning || model.isDeleting)
            }
        }
    }
}
