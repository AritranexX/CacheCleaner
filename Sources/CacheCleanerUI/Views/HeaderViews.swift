import SwiftUI
import CacheCleanerCore

struct DashboardHeader: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "internaldrive.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text("STARTUP DISK")
                        .tracking(1.5)
                    Circle()
                        .fill(Palette.textTertiary.opacity(0.65))
                        .frame(width: 3, height: 3)
                    Text("CACHES OVER 20 MB")
                        .tracking(1.5)
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.textTertiary)

                Text(title)
                    .font(Fonts.display(33, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .contentTransition(.opacity)

                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .contentTransition(.opacity)
            }

            Spacer(minLength: 10)

            GradientButton(
                title: scanButtonTitle,
                systemImage: scanButtonIcon,
                style: model.isScanning ? .secondary : .primary,
                isEnabled: !model.isDeleting && !(model.isScanning && model.isStopping),
                isBusy: model.isScanning && model.isStopping,
                height: 38,
                horizontalPadding: 16,
                fontSize: 13
            ) {
                if model.isScanning {
                    model.cancelScan()
                } else {
                    model.startScan()
                }
            }
            .frame(minWidth: 120)
            .padding(.top, 2)
        }
        .animation(.easeInOut(duration: 0.22), value: title)
    }

    private var title: String {
        if model.isScanning { return "Finding caches worth clearing." }
        if let summary = model.scanSummary, summary.wasCancelled {
            return "Scan stopped. Nothing changed."
        }
        if model.hasCompletedScan {
            if model.items.isEmpty {
                if model.lastFreedBytes > 0 {
                    return "All clear. \(UIFormat.bytes(model.lastFreedBytes)) freed."
                }
                return "No caches over 20 MB found."
            }
            return "\(UIFormat.bytes(model.totalFoundBytes)) of caches found."
        }
        return "Find caches worth clearing."
    }

    private var subtitle: String {
        if model.isScanning {
            return "Checking every accessible folder. Only caches are listed."
        }
        if let summary = model.scanSummary, summary.wasCancelled {
            return "Your files were not changed. Start a new scan when you are ready."
        }
        if model.hasCompletedScan {
            if model.items.isEmpty {
                if model.lastFreedBytes > 0 {
                    return "No caches over 20 MB remain. Apps rebuild what they need."
                }
                return "Nothing over 20 MB to clear. Smaller caches are left alone."
            }
            return "Pick what to erase. Everything here is a cache over 20 MB."
        }
        return "Scans all folders for caches over 20 MB. System files stay protected."
    }

    private var scanButtonTitle: String {
        if model.isScanning {
            return model.isStopping ? "Stopping…" : "Stop scan"
        }
        if model.hasCompletedScan || model.lastAttemptWasCancelled {
            return "Scan again"
        }
        return "Scan now"
    }

    private var scanButtonIcon: String? {
        if model.isScanning {
            return model.isStopping ? nil : "stop.fill"
        }
        if model.hasCompletedScan || model.lastAttemptWasCancelled {
            return "arrow.clockwise"
        }
        return "sparkles"
    }
}

// MARK: - Stats row

struct StatsRow: View {
    var body: some View {
        HStack(spacing: 14) {
            SelectedStatCard()
            FoundStatCard()
            CoverageStatCard()
        }
        .frame(height: 118)
    }
}

private struct StatCardShell<Content: View>: View {
    let label: String
    let icon: String
    let tint: Color
    let highlighted: Bool
    let content: Content

    init(label: String, icon: String, tint: Color, highlighted: Bool, @ViewBuilder content: () -> Content) {
        self.label = label
        self.icon = icon
        self.tint = tint
        self.highlighted = highlighted
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(label)
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.15)
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 4)

                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(tint.opacity(0.14))
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .frame(width: 24, height: 24)
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(highlighted ? Palette.selectedCardFill : Palette.panelFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(highlighted ? Palette.selectedCardStroke : Palette.panelStroke, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }
}

private struct StatValueText: View {
    let text: String
    let animationValue: Double?

    var body: some View {
        Group {
            if let animationValue {
                Text(text)
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.45, dampingFraction: 0.86), value: animationValue)
            } else {
                Text(text)
            }
        }
        .font(Fonts.display(29, weight: .bold))
        .monospacedDigit()
        .foregroundStyle(Palette.textPrimary)
        .lineLimit(1)
        .minimumScaleFactor(0.62)
        .frame(height: 36, alignment: .leading)
    }
}

private struct SelectedStatCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        StatCardShell(label: "SELECTED TO ERASE", icon: "sparkles", tint: Palette.mint, highlighted: true) {
            VStack(alignment: .leading, spacing: 0) {
                StatValueText(text: valueText, animationValue: Double(model.selectedBytes))
                Text(footerText)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(height: 16, alignment: .leading)
                Spacer(minLength: 6)
                ProgressTrack(value: fraction, height: 5)
                    .frame(height: 5)
            }
        }
    }

    private var valueText: String {
        if model.isScanning || model.items.isEmpty { return "—" }
        if model.isFiltering && model.filteredItems.isEmpty { return "—" }
        return UIFormat.bytes(model.selectedBytes)
    }

    private var footerText: String {
        if model.isScanning {
            return model.progress.phase == .discovering ? "Looking for caches…" : "Measuring sizes…"
        }
        if model.items.isEmpty {
            if model.hasCompletedScan { return "No caches to select" }
            if model.lastAttemptWasCancelled { return "Scan stopped" }
            return "Nothing selected"
        }
        if model.isFiltering {
            if model.filteredItems.isEmpty { return "No caches shown" }
            if model.selectedCount == 0 { return "None of \(model.filteredItems.count) shown selected" }
            return "\(model.selectedCount) of \(model.filteredItems.count) shown caches selected"
        }
        return "\(model.selectedCount) of \(model.items.count) caches selected"
    }

    private var fraction: Double {
        guard !model.isScanning else { return 0 }
        let total = model.isFiltering ? model.filteredBytes : model.totalFoundBytes
        guard total > 0 else { return 0 }
        return Double(model.selectedBytes) / Double(total)
    }
}

private struct FoundStatCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        StatCardShell(label: "CACHES FOUND", icon: "square.stack.3d.up.fill", tint: Palette.blue, highlighted: false) {
            VStack(alignment: .leading, spacing: 0) {
                StatValueText(text: valueText, animationValue: Double(model.items.count))
                Text(footerText)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(height: 16, alignment: .leading)
            }
        }
    }

    private var valueText: String {
        if model.isScanning { return "—" }
        return UIFormat.count(model.items.count)
    }

    private var footerText: String {
        if model.isScanning {
            if model.progress.phase == .discovering { return "Looking for caches…" }
            return "Weighing \(UIFormat.count(model.progress.candidateCount)) candidates…"
        }
        if model.items.isEmpty {
            if model.hasCompletedScan { return "None over 20 MB" }
            if model.lastAttemptWasCancelled { return "Scan stopped early" }
            return "Not scanned"
        }
        return "\(UIFormat.bytes(model.totalFoundBytes)) on disk"
    }
}

private struct CoverageStatCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        StatCardShell(label: "FOLDERS SCANNED", icon: "folder.fill", tint: Palette.violet, highlighted: false) {
            VStack(alignment: .leading, spacing: 0) {
                StatValueText(text: valueText, animationValue: nil)
                Text(footerText)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(height: 16, alignment: .leading)
            }
        }
    }

    private var valueText: String {
        if model.isScanning {
            return UIFormat.count(model.progress.directoriesVisited)
        }
        if let summary = model.scanSummary {
            return UIFormat.count(summary.directoriesScanned)
        }
        return "—"
    }

    private var footerText: String {
        if model.isScanning {
            return "\(UIFormat.count(model.progress.entriesScanned)) entries checked"
        }
        guard let summary = model.scanSummary else { return "Not scanned yet" }
        if summary.wasCancelled {
            return "Stopped early · \(UIFormat.duration(summary.elapsed))"
        }
        var parts = ["\(UIFormat.count(summary.entriesScanned)) entries", UIFormat.duration(summary.elapsed)]
        if summary.inaccessibleCount > 0 {
            parts.append("\(summary.inaccessibleCount) protected")
        }
        return parts.joined(separator: " · ")
    }
}
