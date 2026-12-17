import SwiftUI
import Observation
import LuminaEditShared

public enum AppThemeMode: String, CaseIterable, Identifiable, Sendable {
    case light
    case darkGray
    case megaDark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .light: return "Claro"
        case .darkGray: return "Estúdio"
        case .megaDark: return "Obsidiana"
        }
    }

    public var iconName: String {
        switch self {
        case .light: return "sun.max"
        case .darkGray: return "circle.lefthalf.filled"
        case .megaDark: return "moon.stars"
        }
    }

    public var next: AppThemeMode {
        switch self {
        case .light: return .darkGray
        case .darkGray: return .megaDark
        case .megaDark: return .light
        }
    }

    public init?(launchArgument: String) {
        switch launchArgument.lowercased() {
        case "light": self = .light
        case "darkgray", "dark_gray", "studio": self = .darkGray
        case "megadark", "mega_dark", "obsidian": self = .megaDark
        default: return nil
        }
    }
}

/// Calibrated darkroom color tokens designed to preserve color accuracy while editing photos.
public struct LuminaPalette: Sendable {
    public let mode: AppThemeMode
    public let preferredColorScheme: ColorScheme

    public let canvas: Color
    public let canvasViewport: Color
    public let surface: Color
    public let surfaceElevated: Color
    public let surfaceSubtle: Color

    public let textPrimary: Color
    public let textSecondary: Color
    public let textTertiary: Color
    public let textOnAccent: Color
    public let textOnPhoto: Color
    public let textOnPhotoSecondary: Color

    /// Restrained optical tungsten-amber accent inspired by camera index dots and darkroom lamps.
    public let accent: Color
    public let accentSoft: Color
    public let hairline: Color
    public let hairlineStrong: Color
    public let destructive: Color
    public let positive: Color

    public let photoScrimTop: Color
    public let photoScrimBottom: Color
    public let glassFallbackTint: Color
    public let overlayStroke: Color
    public let cropMask: Color
    public let shadowSoft: Color

    public static func palette(for mode: AppThemeMode) -> LuminaPalette {
        switch mode {
        case .light:
            return LuminaPalette(
                mode: .light,
                preferredColorScheme: .light,
                canvas: Color(red: 0.961, green: 0.955, blue: 0.938),
                canvasViewport: Color(red: 0.922, green: 0.914, blue: 0.892),
                surface: Color(red: 0.996, green: 0.994, blue: 0.988),
                surfaceElevated: Color(red: 0.938, green: 0.931, blue: 0.912),
                surfaceSubtle: Color(red: 0.905, green: 0.898, blue: 0.878),
                textPrimary: Color(red: 0.086, green: 0.086, blue: 0.094),
                textSecondary: Color(red: 0.376, green: 0.372, blue: 0.392),
                textTertiary: Color(red: 0.556, green: 0.549, blue: 0.568),
                textOnAccent: Color(red: 0.995, green: 0.992, blue: 0.985),
                textOnPhoto: Color(red: 0.985, green: 0.982, blue: 0.975),
                textOnPhotoSecondary: Color(red: 0.880, green: 0.872, blue: 0.855),
                accent: Color(red: 0.768, green: 0.365, blue: 0.153),
                accentSoft: Color(red: 0.768, green: 0.365, blue: 0.153).opacity(0.13),
                hairline: Color.black.opacity(0.085),
                hairlineStrong: Color.black.opacity(0.16),
                destructive: Color(red: 0.780, green: 0.255, blue: 0.220),
                positive: Color(red: 0.180, green: 0.490, blue: 0.355),
                photoScrimTop: Color.black.opacity(0.32),
                photoScrimBottom: Color.black.opacity(0.68),
                glassFallbackTint: Color.white.opacity(0.72),
                overlayStroke: Color.white.opacity(0.45),
                cropMask: Color.black.opacity(0.54),
                shadowSoft: Color.black.opacity(0.24)
            )

        case .darkGray:
            return LuminaPalette(
                mode: .darkGray,
                preferredColorScheme: .dark,
                canvas: Color(red: 0.110, green: 0.110, blue: 0.118),
                canvasViewport: Color(red: 0.075, green: 0.075, blue: 0.082),
                surface: Color(red: 0.153, green: 0.153, blue: 0.165),
                surfaceElevated: Color(red: 0.196, green: 0.196, blue: 0.212),
                surfaceSubtle: Color(red: 0.235, green: 0.235, blue: 0.252),
                textPrimary: Color(red: 0.952, green: 0.946, blue: 0.932),
                textSecondary: Color(red: 0.655, green: 0.648, blue: 0.635),
                textTertiary: Color(red: 0.460, green: 0.456, blue: 0.472),
                textOnAccent: Color(red: 0.080, green: 0.068, blue: 0.055),
                textOnPhoto: Color(red: 0.975, green: 0.972, blue: 0.964),
                textOnPhotoSecondary: Color(red: 0.850, green: 0.842, blue: 0.825),
                accent: Color(red: 0.890, green: 0.580, blue: 0.282),
                accentSoft: Color(red: 0.890, green: 0.580, blue: 0.282).opacity(0.18),
                hairline: Color.white.opacity(0.085),
                hairlineStrong: Color.white.opacity(0.17),
                destructive: Color(red: 0.894, green: 0.353, blue: 0.318),
                positive: Color(red: 0.294, green: 0.659, blue: 0.490),
                photoScrimTop: Color.black.opacity(0.42),
                photoScrimBottom: Color.black.opacity(0.76),
                glassFallbackTint: Color(red: 0.16, green: 0.16, blue: 0.17).opacity(0.78),
                overlayStroke: Color.white.opacity(0.45),
                cropMask: Color.black.opacity(0.58),
                shadowSoft: Color.black.opacity(0.35)
            )

        case .megaDark:
            return LuminaPalette(
                mode: .megaDark,
                preferredColorScheme: .dark,
                canvas: Color(red: 0.000, green: 0.000, blue: 0.000),
                canvasViewport: Color(red: 0.000, green: 0.000, blue: 0.000),
                surface: Color(red: 0.062, green: 0.062, blue: 0.070),
                surfaceElevated: Color(red: 0.102, green: 0.102, blue: 0.114),
                surfaceSubtle: Color(red: 0.145, green: 0.145, blue: 0.160),
                textPrimary: Color(red: 0.968, green: 0.964, blue: 0.952),
                textSecondary: Color(red: 0.615, green: 0.612, blue: 0.630),
                textTertiary: Color(red: 0.400, green: 0.398, blue: 0.420),
                textOnAccent: Color(red: 0.050, green: 0.042, blue: 0.032),
                textOnPhoto: Color(red: 0.985, green: 0.982, blue: 0.975),
                textOnPhotoSecondary: Color(red: 0.840, green: 0.834, blue: 0.820),
                accent: Color(red: 0.930, green: 0.632, blue: 0.328),
                accentSoft: Color(red: 0.930, green: 0.632, blue: 0.328).opacity(0.20),
                hairline: Color.white.opacity(0.095),
                hairlineStrong: Color.white.opacity(0.20),
                destructive: Color(red: 0.930, green: 0.380, blue: 0.345),
                positive: Color(red: 0.325, green: 0.700, blue: 0.525),
                photoScrimTop: Color.black.opacity(0.46),
                photoScrimBottom: Color.black.opacity(0.82),
                glassFallbackTint: Color(red: 0.07, green: 0.07, blue: 0.08).opacity(0.84),
                overlayStroke: Color.white.opacity(0.50),
                cropMask: Color.black.opacity(0.66),
                shadowSoft: Color.black.opacity(0.45)
            )
        }
    }
}

public struct LuminaTypography: Sendable {
    public let wordmark = Font.system(.title2, design: .serif, weight: .semibold)
    public let screenTitle = Font.system(.title3, design: .default, weight: .semibold)
    public let heroTitle = Font.system(.title2, design: .serif, weight: .medium)
    public let sectionTitle = Font.system(.headline, design: .default, weight: .semibold)
    public let cardTitle = Font.system(.subheadline, design: .default, weight: .semibold)
    public let body = Font.system(.subheadline, design: .default, weight: .regular)
    public let bodyEmphasized = Font.system(.subheadline, design: .default, weight: .medium)
    public let label = Font.system(.footnote, design: .default, weight: .medium)
    public let caption = Font.system(.caption, design: .default, weight: .regular)
    public let captionEmphasized = Font.system(.caption, design: .default, weight: .semibold)
    public let micro = Font.system(.caption2, design: .default, weight: .medium)
    /// Tabular viewfinder typography for EV stops, Kelvin, crop angles, and pixel dimensions.
    public let telemetry = Font.system(.footnote, design: .monospaced, weight: .medium)
    public let telemetrySmall = Font.system(.caption2, design: .monospaced, weight: .medium)
    public let telemetryLarge = Font.system(.callout, design: .monospaced, weight: .semibold)
    public let padAxis = Font.system(size: 8.5, weight: .semibold, design: .monospaced)
    public let badgeMicro = Font.system(size: 9.5, weight: .semibold, design: .monospaced)
    public let emptyStateIcon = Font.system(size: 36, weight: .light)

    public init() {}
}

public struct LuminaMetrics: Sendable {
    public let spacingXXS: CGFloat = 4
    public let spacingXS: CGFloat = 8
    public let spacingSM: CGFloat = 12
    public let spacingMD: CGFloat = 16
    public let spacingLG: CGFloat = 22
    public let spacingXL: CGFloat = 30

    public let radiusXS: CGFloat = 8
    public let radiusSM: CGFloat = 12
    public let radiusMD: CGFloat = 18
    public let radiusLG: CGFloat = 24
    public let radiusXL: CGFloat = 30
    public let radiusPill: CGFloat = 999

    public let hairline: CGFloat = 0.5
    public let touchTarget: CGFloat = 44
    public let dockHeight: CGFloat = 58
    public let gridGap: CGFloat = 2

    public init() {}
}

@MainActor
@Observable
public final class ThemeManager {
    private static let storageKey = "lumina.selectedThemeMode"

    public var mode: AppThemeMode {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: Self.storageKey)
        }
    }

    public let typography = LuminaTypography()
    public let metrics = LuminaMetrics()

    public var palette: LuminaPalette {
        LuminaPalette.palette(for: mode)
    }

    public init(overrideMode: AppThemeMode? = nil) {
        if let overrideMode {
            self.mode = overrideMode
        } else if let saved = UserDefaults.standard.string(forKey: Self.storageKey),
                  let restored = AppThemeMode(rawValue: saved) {
            self.mode = restored
        } else {
            self.mode = .darkGray
        }
    }

    public func cycleTheme() {
        mode = mode.next
    }
}

public extension RGBColorToken {
    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }
}
