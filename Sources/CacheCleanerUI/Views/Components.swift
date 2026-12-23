import SwiftUI
import AppKit
import CacheCleanerCore

// MARK: - Background and window

/// Small observable hover flag. The basic Command Line Tools do not include SwiftUI's @State
/// macro plugin, so local view state uses ordinary ObservableObject wrappers instead.
final class HoverState: ObservableObject {
    @Published private(set) var isHovered = false

    func set(_ value: Bool) {
        if isHovered != value { isHovered = value }
    }
}

struct AppBackground: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [Palette.bgTop, Color(hex: "080E13"), Palette.bgBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [Color(hex: "2DD4BF").opacity(0.17), Color(hex: "2DD4BF").opacity(0.0)],
                    center: .center,
                    startRadius: 0,
                    endRadius: 460
                )
                .frame(width: 920, height: 920)
                .position(x: geo.size.width * 0.70, y: -90)

                RadialGradient(
                    colors: [Color(hex: "3B82F6").opacity(0.11), Color(hex: "3B82F6").opacity(0.0)],
                    center: .center,
                    startRadius: 0,
                    endRadius: 430
                )
                .frame(width: 860, height: 860)
                .position(x: geo.size.width * 0.16, y: geo.size.height * 1.03)

                RadialGradient(
                    colors: [Color(hex: "8B5CF6").opacity(0.07), Color(hex: "8B5CF6").opacity(0.0)],
                    center: .center,
                    startRadius: 0,
                    endRadius: 380
                )
                .frame(width: 760, height: 760)
                .position(x: geo.size.width * 0.98, y: geo.size.height * 0.88)

                LinearGradient(
                    colors: [Color.white.opacity(0.035), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Applies the window chrome once the SwiftUI view is attached to its NSWindow.
struct WindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { [weak view] in
            guard let window = view?.window else { return }
            window.title = "CacheCleaner"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.styleMask.insert(.fullSizeContentView)
            window.isOpaque = true
            window.backgroundColor = NSColor(srgbRed: 0.031, green: 0.047, blue: 0.063, alpha: 1)
            window.hasShadow = true
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - Panels

struct GlassPanel: ViewModifier {
    var cornerRadius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Palette.panelFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Palette.panelStroke, lineWidth: 1)
                    .allowsHitTesting(false)
            )
    }
}

extension View {
    func glassPanel(cornerRadius: CGFloat = 22) -> some View {
        modifier(GlassPanel(cornerRadius: cornerRadius))
    }
}

// MARK: - Buttons

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct GradientButton: View {
    enum Style {
        case primary
        case destructive
        case secondary
        case ghost
    }

    private let title: String
    private let systemImage: String?
    private let style: Style
    private let isEnabled: Bool
    private let isBusy: Bool
    private let height: CGFloat
    private let horizontalPadding: CGFloat
    private let fontSize: CGFloat
    private let action: () -> Void

    @StateObject private var hover = HoverState()

    init(
        title: String,
        systemImage: String? = nil,
        style: Style = .primary,
        isEnabled: Bool = true,
        isBusy: Bool = false,
        height: CGFloat = 36,
        horizontalPadding: CGFloat = 16,
        fontSize: CGFloat = 13,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.style = style
        self.isEnabled = isEnabled
        self.isBusy = isBusy
        self.height = height
        self.horizontalPadding = horizontalPadding
        self.fontSize = fontSize
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if isBusy {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                        .tint(foreground)
                        .scaleEffect(0.72)
                        .frame(width: 12, height: 12)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: fontSize - 0.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: fontSize, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background(buttonBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(hover.isHovered && isEnabled && (style == .primary || style == .destructive) ? 0.09 : 0))
            )
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 1)
            )
            .shadow(color: shadowColor, radius: hover.isHovered && isEnabled ? 14 : 8, x: 0, y: hover.isHovered && isEnabled ? 6 : 3)
            .scaleEffect(hover.isHovered && isEnabled ? 1.018 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.42)
        .onHover { inside in
            guard isEnabled else { return }
            withAnimation(.easeOut(duration: 0.16)) { hover.set(inside) }
        }
    }

    private var foreground: Color {
        switch style {
        case .primary, .destructive: return Palette.ink
        case .secondary: return Palette.textPrimary
        case .ghost: return Palette.mint
        }
    }

    @ViewBuilder
    private var buttonBackground: some View {
        switch style {
        case .primary: Palette.mintGradient
        case .destructive: Palette.eraseGradient
        case .secondary: Color.white.opacity(hover.isHovered ? 0.12 : 0.075)
        case .ghost: Color.clear
        }
    }

    private var borderColor: Color {
        switch style {
        case .primary, .destructive: return Color.white.opacity(0.24)
        case .secondary: return Color.white.opacity(hover.isHovered ? 0.18 : 0.10)
        case .ghost: return Color.clear
        }
    }

    private var shadowColor: Color {
        switch style {
        case .primary: return Palette.mint.opacity(hover.isHovered ? 0.28 : 0.18)
        case .destructive: return Palette.coral.opacity(hover.isHovered ? 0.28 : 0.18)
        case .secondary: return Color.black.opacity(0.18)
        case .ghost: return Color.clear
        }
    }
}

/// Small text button used inside cards and empty states.
struct MiniLinkButton: View {
    private let title: String
    private let systemImage: String?
    private let tint: Color
    private let action: () -> Void
    @StateObject private var hover = HoverState()

    init(title: String, systemImage: String? = nil, tint: Color = Palette.mint, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 11.5, weight: .semibold))
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 9.5, weight: .bold))
                }
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.opacity(hover.isHovered ? 0.20 : 0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(tint.opacity(hover.isHovered ? 0.34 : 0.18), lineWidth: 1)
            )
            .scaleEffect(hover.isHovered ? 1.015 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.15)) { hover.set(inside) }
        }
    }
}

// MARK: - Checkbox

struct Checkbox: View {
    private let isOn: Bool
    private let isMixed: Bool
    private let isEnabled: Bool
    private let tint: Color
    private let action: () -> Void
    @StateObject private var hover = HoverState()

    init(
        isOn: Bool,
        isMixed: Bool = false,
        isEnabled: Bool = true,
        tint: Color = Palette.mint,
        action: @escaping () -> Void
    ) {
        self.isOn = isOn
        self.isMixed = isMixed
        self.isEnabled = isEnabled
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .fill(fillColor)
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: 1.25)

                if isMixed {
                    RoundedRectangle(cornerRadius: 1.2)
                        .fill(Palette.ink)
                        .frame(width: 9, height: 2.2)
                } else if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .frame(width: 20, height: 20)
            .scaleEffect(isOn || isMixed ? 1 : (hover.isHovered ? 1.05 : 1))
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.14)) { hover.set(inside) }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isOn)
        .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isMixed)
        .accessibilityValue(isMixed ? "Partially selected" : (isOn ? "Selected" : "Not selected"))
    }

    private var fillColor: Color {
        if isOn || isMixed { return tint }
        return hover.isHovered ? Color.white.opacity(0.11) : Color.white.opacity(0.045)
    }

    private var strokeColor: Color {
        if isOn || isMixed { return Color.clear }
        return hover.isHovered ? Color.white.opacity(0.34) : Color.white.opacity(0.22)
    }
}

// MARK: - Badges and progress

struct PillBadge: View {
    let text: String
    let tint: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule(style: .continuous).fill(tint.opacity(0.12)))
        .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.18), lineWidth: 1))
    }
}

struct ProgressTrack: View {
    private let value: Double?
    private let height: CGFloat
    private let tint: LinearGradient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(value: Double?, height: CGFloat = 7, tint: LinearGradient = Palette.mintGradient) {
        self.value = value
        self.height = height
        self.tint = tint
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.07))

                if let value {
                    Capsule(style: .continuous)
                        .fill(tint)
                        .frame(width: max(height, geo.size.width * min(max(value, 0), 1)))
                        .animation(.easeOut(duration: 0.28), value: value)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { timeline in
                        let period = 1.55
                        let raw = reduceMotion
                            ? 0.35
                            : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                        let barWidth = geo.size.width * 0.34
                        Capsule(style: .continuous)
                            .fill(tint)
                            .frame(width: barWidth)
                            .offset(x: -barWidth + (geo.size.width + barWidth) * raw)
                    }
                }
            }
            .clipShape(Capsule(style: .continuous))
        }
        .frame(height: height)
    }
}

// MARK: - Icons

struct CacheIconTile: View {
    let item: CacheItem

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(item.category.tint.opacity(0.13))
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(item.category.tint.opacity(0.17), lineWidth: 1)
            Image(systemName: item.isDirectory ? item.category.iconName : "doc.fill")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(item.category.tint)
        }
        .frame(width: 38, height: 38)
    }
}

// MARK: - Toast and blocking overlay

struct ToastView: View {
    let message: ToastMessage

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.18))
                Image(systemName: message.kind == .success ? "checkmark" : "info.circle.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(tint)
            }
            .frame(width: 26, height: 26)

            Text(message.text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .padding(.leading, 10)
        .padding(.trailing, 16)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: "132027"))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.38), radius: 20, x: 0, y: 9)
    }

    private var tint: Color {
        message.kind == .success ? Palette.mint : Palette.blue
    }
}

struct DeletingOverlay: View {
    let count: Int
    let bytes: Int64

    var body: some View {
        ZStack {
            Color.black.opacity(0.52)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Palette.mint.opacity(0.10))
                        .frame(width: 62, height: 62)
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.large)
                        .tint(Palette.mint)
                }

                Text(count == 1 ? "Erasing 1 cache…" : "Erasing \(count) caches…")
                    .font(Fonts.display(19, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)

                Text("Permanently removing \(UIFormat.bytes(bytes)). Trash is skipped.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 26)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(hex: "101A20"))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.45), radius: 30, x: 0, y: 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
