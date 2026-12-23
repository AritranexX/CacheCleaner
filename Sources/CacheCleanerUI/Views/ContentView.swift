import SwiftUI
import AppKit
import Combine
import CacheCleanerCore

public struct ContentView: View {
    @EnvironmentObject var model: AppModel

    public init() {}

    public var body: some View {
        ZStack {
            AppBackground()

            HStack(spacing: 0) {
                SidebarView()
                mainContent
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if model.isDeleting {
                DeletingOverlay(count: model.deletingCount, bytes: model.deletingBytes)
                    .transition(.opacity)
                    .zIndex(2)
            }

            if let toast = model.toast {
                ToastView(message: toast)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(3)
                    .allowsHitTesting(false)
            }
        }
        .frame(minWidth: 1080, minHeight: 720)
        .background(WindowAccessor())
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.22), value: model.isDeleting)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: model.toast)
        .onAppear { model.onAppear() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshAccessStatus()
        }
        .alert(item: $model.activeAlert) { alert in
            makeAlert(alert)
        }
    }

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            DashboardHeader()
                .padding(.bottom, 16)

            StatsRow()
                .padding(.bottom, 14)

            CleanupPanel()
        }
        .padding(.horizontal, 32)
        .padding(.top, 44)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func makeAlert(_ alert: AppAlert) -> Alert {
        switch alert {
        case .confirmErase(_, let count, let bytes):
            let noun = count == 1 ? "cache" : "caches"
            let title = "Erase \(count) \(noun) permanently?"
            let message = "This removes \(UIFormat.bytes(bytes)) from your Mac and skips the Trash. Apps rebuild caches when they need them."
            return Alert(
                title: Text(title),
                message: Text(message),
                primaryButton: .destructive(Text("Erase Permanently")) {
                    model.confirmErase()
                },
                secondaryButton: .cancel(Text("Cancel"))
            )

        case .deleteFailures(_, let succeededCount, let failures):
            let title = succeededCount == 0 ? "Caches were not erased" : "Some caches were not erased"
            var lines: [String] = []
            if succeededCount > 0 {
                lines.append("\(succeededCount) \(succeededCount == 1 ? "cache was" : "caches were") erased.")
            }
            if let first = failures.first {
                lines.append("\(UIFormat.abbreviatedPath(first.path, homePath: model.rules.homePath))\n\(first.reason)")
            }
            if failures.count > 1 {
                let remaining = failures.count - 1
                lines.append("\(remaining) more \(remaining == 1 ? "item" : "items") could not be erased.")
            }
            return Alert(
                title: Text(title),
                message: Text(lines.joined(separator: "\n\n")),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}
