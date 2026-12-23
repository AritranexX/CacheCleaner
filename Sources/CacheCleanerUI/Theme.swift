import SwiftUI
import CacheCleanerCore

enum Palette {
    static let bgTop = Color(hex: "0A1117")
    static let bgBottom = Color(hex: "070B0F")
    static let ink = Color(hex: "051614")

    static let textPrimary = Color(hex: "F3F8FA")
    static let textSecondary = Color(hex: "A8B8C0")
    static let textTertiary = Color(hex: "7F929C")

    static let mint = Color(hex: "63EBD0")
    static let blue = Color(hex: "57C7FF")
    static let violet = Color(hex: "B7A4FF")
    static let orange = Color(hex: "FFB45C")
    static let coral = Color(hex: "FF7B78")

    static let mintGradient = LinearGradient(
        colors: [Color(hex: "7CF5DB"), Color(hex: "45C9EE")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let eraseGradient = LinearGradient(
        colors: [Color(hex: "FFB07A"), Color(hex: "FF7F90")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let panelFill = LinearGradient(
        colors: [Color.white.opacity(0.068), Color.white.opacity(0.034)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let panelStroke = LinearGradient(
        colors: [Color.white.opacity(0.15), Color.white.opacity(0.05)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let selectedCardFill = LinearGradient(
        colors: [Color(hex: "63EBD0").opacity(0.16), Color(hex: "57C7FF").opacity(0.065), Color.white.opacity(0.035)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let selectedCardStroke = LinearGradient(
        colors: [Color(hex: "63EBD0").opacity(0.32), Color(hex: "57C7FF").opacity(0.12)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red, green, blue, alpha: Double
        switch cleaned.count {
        case 6:
            red = Double((value >> 16) & 0xFF) / 255
            green = Double((value >> 8) & 0xFF) / 255
            blue = Double(value & 0xFF) / 255
            alpha = 1
        case 8:
            red = Double((value >> 24) & 0xFF) / 255
            green = Double((value >> 16) & 0xFF) / 255
            blue = Double((value >> 8) & 0xFF) / 255
            alpha = Double(value & 0xFF) / 255
        default:
            red = 1
            green = 1
            blue = 1
            alpha = 1
        }
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

extension CacheCategory {
    var title: String {
        switch self {
        case .apps: return "App cache"
        case .developer: return "Developer"
        case .trash: return "In Trash"
        }
    }

    var iconName: String {
        switch self {
        case .apps: return "square.stack.3d.up.fill"
        case .developer: return "hammer.fill"
        case .trash: return "trash.fill"
        }
    }

    var tint: Color {
        switch self {
        case .apps: return Palette.blue
        case .developer: return Palette.violet
        case .trash: return Palette.orange
        }
    }
}

enum Fonts {
    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func text(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

enum UIFormat {
    /// Finder-style decimal units, matching the 20,000,000 byte cutoff.
    static func bytes(_ value: Int64) -> String {
        let amount = Double(max(0, value))
        if amount >= 1_000_000_000 {
            let gb = amount / 1_000_000_000
            if gb >= 100 { return String(format: "%.0f GB", gb) }
            if gb >= 10 { return String(format: "%.1f GB", gb) }
            return String(format: "%.2f GB", gb)
        }
        if amount >= 1_000_000 {
            let mb = amount / 1_000_000
            if mb >= 100 { return String(format: "%.0f MB", mb) }
            return String(format: "%.1f MB", mb)
        }
        if amount >= 1_000 {
            return String(format: "%.0f KB", amount / 1_000)
        }
        return "\(Int(amount)) B"
    }

    static func count(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        if seconds < 60 { return String(format: "%.1f s", seconds) }
        let minutes = Int(seconds) / 60
        let rest = Int(seconds) % 60
        return "\(minutes)m \(String(format: "%02d", rest))s"
    }

    static func abbreviatedPath(_ path: String, homePath: String) -> String {
        if path == homePath { return "~" }
        if path.hasPrefix(homePath + "/") {
            return "~" + path.dropFirst(homePath.count)
        }
        return path
    }
}
