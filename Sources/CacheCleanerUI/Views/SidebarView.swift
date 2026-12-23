import SwiftUI
import CacheCleanerCore

struct SidebarView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand

            Text("LIBRARY")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(Palette.textTertiary)
                .padding(.leading, 4)
                .padding(.top, 28)

            VStack(spacing: 4) {
                ForEach(CategoryFilter.allCases) { filter in
                    SidebarFilterRow(
                        filter: filter,
                        countText: countText(for: filter),
                        isSelected: model.filter == filter,
                        action: {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                model.filter = filter
                            }
                        }
                    )
                }
            }
            .padding(.top, 10)

            Spacer(minLength: 14)

            SafetyCard()

            FullDiskAccessCard(granted: model.accessGranted, openSettings: {
                model.openFullDiskAccessSettings()
            })
            .padding(.top, 12)

            footer
                .padding(.top, 14)
        }
        .padding(.horizontal, 16)
        .padding(.top, 50)
        .padding(.bottom, 18)
        .frame(width: 244, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            ZStack(alignment: .trailing) {
                LinearGradient(
                    colors: [Color.white.opacity(0.055), Color.white.opacity(0.016)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(width: 1)
            }
            .ignoresSafeArea()
        )
    }

    private var brand: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Palette.mintGradient)
                Image(systemName: "sparkles")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.ink)
            }
            .frame(width: 36, height: 36)
            .shadow(color: Palette.mint.opacity(0.30), radius: 12, x: 0, y: 4)

            VStack(alignment: .leading, spacing: 1) {
                Text("CacheCleaner")
                    .font(Fonts.display(16.5, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                Text("Clean space, safely.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Palette.textTertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 2)
    }

    private func countText(for filter: CategoryFilter) -> String {
        if model.isScanning { return "…" }
        return "\(model.count(for: filter))"
    }

    private var footer: some View {
        HStack(spacing: 5) {
            Image(systemName: "lock.fill")
                .font(.system(size: 8.5, weight: .semibold))
            Text("100% local · nothing leaves this Mac")
                .font(.system(size: 10.2, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(Palette.textTertiary)
        .padding(.leading, 4)
    }
}

// MARK: - Filter row

private struct SidebarFilterRow: View {
    let filter: CategoryFilter
    let countText: String
    let isSelected: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    init(filter: CategoryFilter, countText: String, isSelected: Bool, action: @escaping () -> Void) {
        self.filter = filter
        self.countText = countText
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: filter.iconName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? Palette.mint : Palette.textSecondary)

                Text(filter.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Palette.textPrimary : Palette.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text(countText)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Palette.mint : Palette.textTertiary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(isSelected ? Palette.mint.opacity(0.15) : Color.white.opacity(0.055))
                    )
                    .frame(minWidth: 28)
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.085) : (hover.isHovered ? Color.white.opacity(0.042) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isSelected ? Color.white.opacity(0.085) : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.15)) { hover.set(inside) }
        }
        .accessibilityLabel(countText == "…" ? filter.title : "\(filter.title), \(countText) caches")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

// MARK: - Sidebar cards

private struct SafetyCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.mint)
                Text("Safe by design")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.textPrimary)
            }

            VStack(alignment: .leading, spacing: 6) {
                SafetyLine(text: "Only real cache locations are offered")
                SafetyLine(text: "System files and apps are protected")
                SafetyLine(text: "Erase skips Trash permanently")
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(cornerRadius: 16)
    }
}

private struct SafetyLine: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Circle()
                .fill(Palette.mint.opacity(0.75))
                .frame(width: 4, height: 4)
                .padding(.top, 5.5)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct FullDiskAccessCard: View {
    let granted: Bool
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(statusColor.opacity(0.14))
                        .frame(width: 28, height: 28)
                    Image(systemName: granted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(statusColor)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Full Disk Access")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                    Text(granted ? "On · widest scan" : "Limited · some folders skipped")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(statusColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
            }

            Text(granted
                 ? "Protected folders can be checked. Deletion rules still apply."
                 : "macOS hides some folders until you allow access in System Settings.")
                .font(.system(size: 11))
                .foregroundStyle(Palette.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            if !granted {
                MiniLinkButton(
                    title: "Open Settings",
                    systemImage: "arrow.up.right",
                    tint: Palette.mint,
                    action: openSettings
                )
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(cornerRadius: 16)
    }

    private var statusColor: Color {
        granted ? Palette.mint : Palette.orange
    }
}
