import SwiftUI
import CacheCleanerCore

struct CleanupPanel: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            panelHeader

            Rectangle()
                .fill(Color.white.opacity(0.065))
                .frame(height: 1)

            if model.isScanning {
                ScanningBody()
                    .transition(.opacity)
            } else if model.items.isEmpty {
                CleanupEmptyBody(
                    kind: emptyKind,
                    freedBytes: model.lastFreedBytes,
                    onScan: { model.startScan() }
                )
                .transition(.opacity)
            } else {
                listColumnHeader

                if model.filteredItems.isEmpty {
                    NoMatchesBody(action: { model.clearFilters() })
                        .transition(.opacity)
                } else {
                    cacheList
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .glassPanel(cornerRadius: 22)
        .animation(.easeInOut(duration: 0.24), value: model.isScanning)
        .animation(.easeInOut(duration: 0.24), value: model.items.isEmpty)
    }

    private var emptyKind: CleanupEmptyKind {
        if model.lastAttemptWasCancelled { return .stopped }
        if model.hasCompletedScan {
            return model.lastFreedBytes > 0 ? .allClear : .noneFound
        }
        return .idle
    }

    // MARK: - Header

    private var panelHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(model.isScanning ? "Scanning the startup disk" : "Caches to review")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)

                if model.isScanning {
                    PillBadge(text: "LIVE", tint: Palette.mint)
                } else {
                    countPill
                }
            }

            Spacer(minLength: 8)

            if model.isScanning {
                Text(scanningCaption)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)
            } else if !model.items.isEmpty {
                SearchField(text: $model.searchText)

                GradientButton(
                    title: eraseButtonTitle,
                    systemImage: "trash.fill",
                    style: .destructive,
                    isEnabled: model.selectedCount > 0 && !model.isDeleting,
                    height: 34,
                    horizontalPadding: 14,
                    fontSize: 12.5,
                    action: { model.requestErase() }
                )
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 15)
        .padding(.bottom, 13)
    }

    private var countPill: some View {
        let tint = model.items.isEmpty ? Palette.textTertiary : Palette.mint
        return Text("\(model.items.count)")
            .font(.system(size: 11.5, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule(style: .continuous).fill(tint.opacity(0.12)))
            .frame(minWidth: 26)
    }

    private var scanningCaption: String {
        if model.isStopping { return "Finishing the current folder…" }
        return model.progress.phase == .discovering ? "Checking folders" : "Measuring caches"
    }

    private var eraseButtonTitle: String {
        if model.selectedCount == 0 {
            return model.isFiltering && model.filteredItems.isEmpty ? "No caches shown" : "Select caches to erase"
        }
        return "Erase \(model.selectedCount) · \(UIFormat.bytes(model.selectedBytes))"
    }

    // MARK: - List

    private var listColumnHeader: some View {
        HStack(spacing: 10) {
            Checkbox(
                isOn: model.allVisibleSelected,
                isMixed: model.someVisibleSelected,
                isEnabled: !model.filteredItems.isEmpty && !model.isDeleting,
                action: { model.toggleAllVisible() }
            )
            .accessibilityLabel(model.allVisibleSelected ? "Deselect all shown caches" : "Select all shown caches")

            Button(action: { model.toggleAllVisible() }) {
                Text(model.allVisibleSelected ? "Deselect all shown" : "Select all shown")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.filteredItems.isEmpty ? Palette.textTertiary : Palette.textSecondary)
            }
            .buttonStyle(.plain)
            .disabled(model.filteredItems.isEmpty || model.isDeleting)

            Spacer(minLength: 8)

            Text("SIZE ON DISK")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(Palette.textTertiary)
                .padding(.trailing, 10)
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 7)
    }

    private var cacheList: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(spacing: 2) {
                ForEach(model.filteredItems) { item in
                    CacheRow(
                        item: item,
                        isSelected: model.selectedIDs.contains(item.id),
                        failure: model.failedMessages[item.id],
                        isEnabled: !model.isDeleting,
                        homePath: model.rules.homePath,
                        onToggle: { model.toggle(item) }
                    )
                    .transition(
                        .asymmetric(
                            insertion: .opacity,
                            removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
                        )
                    )
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 2)
            .padding(.bottom, 12)
            .animation(.spring(response: 0.42, dampingFraction: 0.86), value: model.filteredItems.map(\.id))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Search field

struct SearchField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    init(text: Binding<String>) {
        self._text = text
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(focused ? Palette.mint : Palette.textTertiary)

            TextField(
                "",
                text: $text,
                prompt: Text("Search caches").foregroundColor(Palette.textTertiary)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Palette.textPrimary)
            .focused($focused)

            if !text.isEmpty {
                Button(action: { text = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.textTertiary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 186, height: 34)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.048))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(focused ? Palette.mint.opacity(0.55) : Color.white.opacity(0.085), lineWidth: 1)
        )
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}

// MARK: - Row

struct CacheRow: View {
    let item: CacheItem
    let isSelected: Bool
    let failure: String?
    let isEnabled: Bool
    let homePath: String
    let onToggle: () -> Void

    @StateObject private var hover = HoverState()

    init(
        item: CacheItem,
        isSelected: Bool,
        failure: String?,
        isEnabled: Bool,
        homePath: String,
        onToggle: @escaping () -> Void
    ) {
        self.item = item
        self.isSelected = isSelected
        self.failure = failure
        self.isEnabled = isEnabled
        self.homePath = homePath
        self.onToggle = onToggle
    }

    var body: some View {
        HStack(spacing: 11) {
            Checkbox(isOn: isSelected, isEnabled: isEnabled, action: onToggle)
                .accessibilityLabel(isSelected ? "Deselect \(item.name)" : "Select \(item.name)")

            CacheIconTile(item: item)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if failure != nil {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Palette.coral)
                            .help(failure ?? "")
                    }
                }

                Text(UIFormat.abbreviatedPath(item.parentPath, homePath: homePath))
                    .font(.system(size: 11.5))
                    .foregroundStyle(failure != nil ? Palette.coral.opacity(0.9) : Palette.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.path)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            PillBadge(text: item.category.title, tint: item.category.tint)

            Text(UIFormat.bytes(item.sizeBytes))
                .font(Fonts.display(13.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
                .frame(minWidth: 84, alignment: .trailing)
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.vertical, 9)
        .frame(minHeight: 62)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(hover.isHovered && isEnabled ? Color.white.opacity(0.06) : (isSelected ? Color.white.opacity(0.028) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(hover.isHovered && isEnabled ? Color.white.opacity(0.085) : Color.clear, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onHover { inside in
            guard isEnabled else { return }
            withAnimation(.easeOut(duration: 0.14)) { hover.set(inside) }
        }
    }
}

// MARK: - Scanning body

struct ScanningBody: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)

            RadarView()

            Text(title)
                .font(Fonts.display(20, weight: .bold))
                .foregroundStyle(Palette.textPrimary)
                .padding(.top, 10)

            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .frame(maxWidth: 430)
                .padding(.top, 5)

            VStack(spacing: 7) {
                ProgressTrack(value: progressValue, height: 7)
                HStack {
                    Text(progressCaption)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(progressDetail)
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: 450)
            .padding(.top, 16)

            HStack(spacing: 0) {
                ScanMetric(label: "FOLDERS", value: UIFormat.count(model.progress.directoriesVisited))
                metricDivider
                ScanMetric(label: "ENTRIES CHECKED", value: UIFormat.count(model.progress.entriesScanned))
                metricDivider
                ScanMetric(label: "CANDIDATES", value: UIFormat.count(model.progress.candidateCount))
            }
            .frame(maxWidth: 450)
            .padding(.top, 16)

            HStack(spacing: 6) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(UIFormat.abbreviatedPath(model.progress.currentPath, homePath: model.rules.homePath))
                    .font(.system(size: 10.8, weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .foregroundStyle(Palette.textTertiary)
            .frame(maxWidth: 520)
            .frame(height: 14)
            .padding(.top, 13)
            .padding(.horizontal, 20)

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var title: String {
        if model.isStopping { return "Stopping safely." }
        return model.progress.phase == .discovering ? "Checking every folder." : "Weighing what we found."
    }

    private var subtitle: String {
        if model.isStopping {
            return "Finishing the current folder. Nothing on your Mac has been changed."
        }
        if model.progress.phase == .discovering {
            return "Looking for caches in every accessible folder. Files are not changed."
        }
        return "Adding up real disk usage. Only caches over 20 MB will be listed."
    }

    private var progressValue: Double? {
        guard model.progress.phase == .measuring else { return nil }
        let total = model.progress.candidateCount
        guard total > 0 else { return 1 }
        return Double(model.progress.measuredCount) / Double(total)
    }

    private var progressCaption: String {
        if model.isStopping { return "Stopping" }
        if model.progress.phase == .discovering { return "Scanning the startup disk" }
        return "Measuring \(UIFormat.count(model.progress.candidateCount)) cache locations"
    }

    private var progressDetail: String {
        if model.progress.phase == .discovering {
            return "\(UIFormat.count(model.progress.candidateCount)) spotted"
        }
        return "\(UIFormat.count(model.progress.measuredCount)) of \(UIFormat.count(model.progress.candidateCount))"
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.075))
            .frame(width: 1, height: 26)
    }
}

private struct RadarView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate

            ZStack {
                RadialGradient(
                    colors: [Palette.mint.opacity(0.22), Color.clear],
                    center: .center,
                    startRadius: 2,
                    endRadius: 78
                )
                .frame(width: 156, height: 156)

                Circle()
                    .stroke(Color.white.opacity(0.065), lineWidth: 1)
                    .frame(width: 120, height: 120)

                ForEach(0..<3, id: \.self) { index in
                    let phase = reduceMotion
                        ? 0.4
                        : (time / 2.4 + Double(index) / 3.0).truncatingRemainder(dividingBy: 1.0)

                    Circle()
                        .stroke(Palette.mint.opacity((1.0 - phase) * 0.36), lineWidth: 1.3)
                        .frame(width: 70, height: 70)
                        .scaleEffect(1.0 + phase * 0.72)
                }

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "13262B"), Color(hex: "0B161B")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 64, height: 64)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Palette.mint.opacity(0.70), Palette.blue.opacity(0.24)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.2
                            )
                    )
                    .shadow(color: Palette.mint.opacity(0.30), radius: 18, x: 0, y: 0)

                Image(systemName: "sparkles")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Palette.mintGradient)
            }
            .frame(width: 126, height: 126)
        }
        .frame(width: 126, height: 126)
    }
}

private struct ScanMetric: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 9.5, weight: .bold))
                .tracking(1.05)
                .foregroundStyle(Palette.textTertiary)
                .lineLimit(1)
            Text(value)
                .font(Fonts.display(17.5, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Empty and no-match states

enum CleanupEmptyKind {
    case idle
    case stopped
    case noneFound
    case allClear
}

struct CleanupEmptyBody: View {
    let kind: CleanupEmptyKind
    let freedBytes: Int64
    let onScan: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 10)

            ZStack {
                Circle()
                    .fill(tint.opacity(0.16))
                    .frame(width: 104, height: 104)
                    .blur(radius: 22)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.16), tint.opacity(0.045)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 76, height: 76)
                    .overlay(Circle().strokeBorder(tint.opacity(0.28), lineWidth: 1))

                Image(systemName: iconName)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 96, height: 96)

            Text(title)
                .font(Fonts.display(21, weight: .bold))
                .foregroundStyle(Palette.textPrimary)
                .padding(.top, 12)

            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2.5)
                .frame(maxWidth: 430)
                .padding(.top, 6)

            GradientButton(
                title: buttonTitle,
                systemImage: buttonIcon,
                style: buttonStyle,
                height: 36,
                horizontalPadding: 16,
                fontSize: 12.5,
                action: onScan
            )
            .padding(.top, 16)

            Spacer(minLength: 10)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var tint: Color {
        kind == .stopped ? Palette.orange : Palette.mint
    }

    private var iconName: String {
        switch kind {
        case .idle: return "sparkles"
        case .stopped: return "stop.fill"
        case .noneFound, .allClear: return "checkmark"
        }
    }

    private var title: String {
        switch kind {
        case .idle: return "Ready when you are."
        case .stopped: return "Scan stopped."
        case .noneFound: return "Nothing to clean."
        case .allClear: return "All clear."
        }
    }

    private var message: String {
        switch kind {
        case .idle:
            return "Scan every accessible folder on this Mac for caches using more than 20 MB. Nothing changes until you confirm."
        case .stopped:
            return "No files were changed. Start a new scan to see all caches over 20 MB."
        case .noneFound:
            return "No caches over 20 MB were found. Smaller caches are left alone."
        case .allClear:
            return "You freed \(UIFormat.bytes(freedBytes)). No caches over 20 MB remain. Apps rebuild caches when they need them."
        }
    }

    private var buttonTitle: String {
        switch kind {
        case .idle: return "Scan now"
        case .stopped: return "Scan again"
        case .noneFound, .allClear: return "Scan again"
        }
    }

    private var buttonIcon: String {
        switch kind {
        case .idle: return "sparkles"
        case .stopped, .noneFound, .allClear: return "arrow.clockwise"
        }
    }

    private var buttonStyle: GradientButton.Style {
        switch kind {
        case .idle, .stopped: return .primary
        case .noneFound, .allClear: return .secondary
        }
    }
}

private struct NoMatchesBody: View {
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 12)

            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.045))
                    .frame(width: 62, height: 62)
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Palette.textSecondary)
            }

            Text("No caches match this view.")
                .font(Fonts.display(19, weight: .bold))
                .foregroundStyle(Palette.textPrimary)
                .padding(.top, 14)

            Text("Try a different search or show every category.")
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.textSecondary)
                .padding(.top, 6)

            MiniLinkButton(
                title: "Show all caches",
                systemImage: "arrow.counterclockwise",
                tint: Palette.mint,
                action: action
            )
            .padding(.top, 14)

            Spacer(minLength: 12)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
