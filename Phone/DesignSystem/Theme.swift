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

/// Calibrated darkroom color tokens designed for neutral color accuracy and pure iOS 26 Liquid Glass.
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

    /// Refined luminous gold micro-accent reserved for active dots, primary CTAs, and active rulers.
    public let accent: Color
    public let accentSoft: Color
    /// Crisp translucent selection highlight inside native Liquid Glass capsules (never brown/muddy).
    public let glassSelectionFill: Color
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
                canvas: Color(red: 0.965, green: 0.965, blue: 0.972),
                canvasViewport: Color(red: 0.935, green: 0.935, blue: 0.945),
                surface: Color(red: 1.0, green: 1.0, blue: 1.0),
                surfaceElevated: Color(red: 0.945, green: 0.945, blue: 0.955),
                surfaceSubtle: Color(red: 0.895, green: 0.895, blue: 0.910),
                textPrimary: Color(red: 0.075, green: 0.075, blue: 0.085),
                textSecondary: Color(red: 0.360, green: 0.365, blue: 0.385),
                textTertiary: Color(red: 0.545, green: 0.550, blue: 0.575),
                textOnAccent: Color(red: 1.0, green: 1.0, blue: 1.0),
                textOnPhoto: Color(red: 0.990, green: 0.990, blue: 0.995),
                textOnPhotoSecondary: Color.white.opacity(0.78),
                accent: Color(red: 0.820, green: 0.530, blue: 0.145),
                accentSoft: Color(red: 0.820, green: 0.530, blue: 0.145).opacity(0.12),
                glassSelectionFill: Color.black.opacity(0.08),
                hairline: Color.black.opacity(0.08),
                hairlineStrong: Color.black.opacity(0.15),
                destructive: Color(red: 0.835, green: 0.235, blue: 0.215),
                positive: Color(red: 0.175, green: 0.640, blue: 0.360),
                photoScrimTop: Color.black.opacity(0.28),
                photoScrimBottom: Color.black.opacity(0.72),
                glassFallbackTint: Color.white.opacity(0.76),
                overlayStroke: Color.white.opacity(0.45),
                cropMask: Color.black.opacity(0.54),
                shadowSoft: Color.black.opacity(0.20)
            )

        case .darkGray:
            return LuminaPalette(
                mode: .darkGray,
                preferredColorScheme: .dark,
                canvas: Color(red: 0.095, green: 0.096, blue: 0.105),
                canvasViewport: Color(red: 0.055, green: 0.056, blue: 0.062),
                surface: Color(red: 0.145, green: 0.147, blue: 0.158),
                surfaceElevated: Color(red: 0.190, green: 0.193, blue: 0.208),
                surfaceSubtle: Color(red: 0.245, green: 0.248, blue: 0.265),
                textPrimary: Color(red: 0.975, green: 0.975, blue: 0.985),
                textSecondary: Color.white.opacity(0.66),
                textTertiary: Color.white.opacity(0.44),
                textOnAccent: Color(red: 0.060, green: 0.055, blue: 0.045),
                textOnPhoto: Color(red: 0.985, green: 0.985, blue: 0.992),
                textOnPhotoSecondary: Color.white.opacity(0.76),
                accent: Color(red: 0.955, green: 0.725, blue: 0.320),
                accentSoft: Color(red: 0.955, green: 0.725, blue: 0.320).opacity(0.16),
                glassSelectionFill: Color.white.opacity(0.16),
                hairline: Color.white.opacity(0.10),
                hairlineStrong: Color.white.opacity(0.18),
                destructive: Color(red: 0.945, green: 0.355, blue: 0.330),
                positive: Color(red: 0.235, green: 0.760, blue: 0.445),
                photoScrimTop: Color.black.opacity(0.36),
                photoScrimBottom: Color.black.opacity(0.78),
                glassFallbackTint: Color(red: 0.15, green: 0.15, blue: 0.17).opacity(0.76),
                overlayStroke: Color.white.opacity(0.45),
                cropMask: Color.black.opacity(0.60),
                shadowSoft: Color.black.opacity(0.34)
            )

        case .megaDark:
            return LuminaPalette(
                mode: .megaDark,
                preferredColorScheme: .dark,
                canvas: Color(red: 0.000, green: 0.000, blue: 0.000),
                canvasViewport: Color(red: 0.000, green: 0.000, blue: 0.000),
                surface: Color(red: 0.070, green: 0.071, blue: 0.078),
                surfaceElevated: Color(red: 0.115, green: 0.117, blue: 0.128),
                surfaceSubtle: Color(red: 0.175, green: 0.178, blue: 0.192),
                textPrimary: Color(red: 0.985, green: 0.985, blue: 0.992),
                textSecondary: Color.white.opacity(0.65),
                textTertiary: Color.white.opacity(0.42),
                textOnAccent: Color(red: 0.045, green: 0.040, blue: 0.032),
                textOnPhoto: Color(red: 0.990, green: 0.990, blue: 0.996),
                textOnPhotoSecondary: Color.white.opacity(0.75),
                accent: Color(red: 0.965, green: 0.745, blue: 0.345),
                accentSoft: Color(red: 0.965, green: 0.745, blue: 0.345).opacity(0.18),
                glassSelectionFill: Color.white.opacity(0.17),
                hairline: Color.white.opacity(0.10),
                hairlineStrong: Color.white.opacity(0.20),
                destructive: Color(red: 0.960, green: 0.375, blue: 0.345),
                positive: Color(red: 0.255, green: 0.790, blue: 0.465),
                photoScrimTop: Color.black.opacity(0.42),
                photoScrimBottom: Color.black.opacity(0.84),
                glassFallbackTint: Color(red: 0.08, green: 0.08, blue: 0.09).opacity(0.82),
                overlayStroke: Color.white.opacity(0.48),
                cropMask: Color.black.opacity(0.68),
                shadowSoft: Color.black.opacity(0.44)
            )
        }
    }
}

/// Cohesive 100% SF Pro typographic hierarchy with intentional weights and tabular numerals.
public struct LuminaTypography: Sendable {
    public let wordmark = Font.system(.title2, design: .default, weight: .bold)
    public let screenTitle = Font.system(.title3, design: .default, weight: .bold)
    public let heroTitle = Font.system(.title2, design: .default, weight: .semibold)
    public let sectionTitle = Font.system(.headline, design: .default, weight: .semibold)
    public let cardTitle = Font.system(.subheadline, design: .default, weight: .semibold)
    public let body = Font.system(.subheadline, design: .default, weight: .regular)
    public let bodyEmphasized = Font.system(.subheadline, design: .default, weight: .semibold)
    public let label = Font.system(.footnote, design: .default, weight: .semibold)
    public let caption = Font.system(.caption, design: .default, weight: .regular)
    public let captionEmphasized = Font.system(.caption, design: .default, weight: .semibold)
    public let micro = Font.system(.caption2, design: .default, weight: .medium)
    /// SF Pro tabular readouts (use with `.monospacedDigit()`) for EV stops, angles, and pixel dimensions.
    public let telemetry = Font.system(.footnote, design: .default, weight: .medium)
    public let telemetrySmall = Font.system(.caption2, design: .default, weight: .semibold)
    public let telemetryLarge = Font.system(.callout, design: .default, weight: .semibold)
    public let stylePill = Font.system(size: 11.5, weight: .semibold, design: .default)
    public let padAxis = Font.system(size: 9.0, weight: .semibold, design: .default)
    public let badgeMicro = Font.system(size: 10.0, weight: .semibold, design: .default)
    public let rulerReadout = Font.system(size: 46, weight: .semibold, design: .default)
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
    public let dockHeight: CGFloat = 56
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
