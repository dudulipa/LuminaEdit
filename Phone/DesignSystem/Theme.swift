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

/// Calibrated darkroom color tokens designed for neutral color accuracy and native iOS 26+ Liquid Glass
/// across Light, Dark Gray (Estúdio), and Mega Dark (Obsidiana).
public struct LuminaPalette: Sendable {
    public let mode: AppThemeMode
    public let preferredColorScheme: ColorScheme

    public let canvas: Color
    public let canvasViewport: Color
    public let surface: Color
    public let surfaceElevated: Color

    public let textPrimary: Color
    public let textSecondary: Color
    public let textTertiary: Color
    public let textOnPhoto: Color
    public let textOnPhotoSecondary: Color

    /// Studio accent for active CTAs, indicators, and rulers.
    public let accent: Color
    /// Authentic iOS 27 yellow-gold `OK` / confirm capsule fill & high-contrast ink.
    public let confirmPillFill: Color
    public let confirmPillText: Color

    /// Crisp translucent selection highlight inside native Liquid Glass capsules.
    public let glassSelectionFill: Color
    public let segmentedSelectedFill: Color

    /// High-contrast circular surface for active Texture / Grain buttons.
    public let activeOrbSurface: Color
    public let activeOrbIcon: Color

    /// Ruler & intensity tick indicators.
    public let rulerTickActive: Color
    public let rulerTickInactive: Color

    /// 2D Dot Matrix Pad optical chrome tokens.
    public let padVignette: Color
    public let padBorderTop: Color
    public let padBorderBottom: Color
    public let padDotBase: Color
    public let padPuckFill: Color
    public let padPuckStroke: Color
    public let padDefaultRing: Color
    public let padShadow: Color

    /// Live RGB histogram channel tints.
    public let histogramRed: Color
    public let histogramGreen: Color
    public let histogramBlue: Color

    public let hairline: Color
    public let hairlineStrong: Color
    public let destructive: Color
    public let positive: Color

    public let photoScrimBottom: Color
    public let cropMask: Color
    public let shadowSoft: Color

    public static func palette(for mode: AppThemeMode) -> LuminaPalette {
        switch mode {
        case .light:
            return LuminaPalette(
                mode: .light,
                preferredColorScheme: .light,
                canvas: Color(red: 0.976, green: 0.976, blue: 0.980),
                canvasViewport: Color(red: 0.976, green: 0.976, blue: 0.980),
                surface: Color(red: 1.0, green: 1.0, blue: 1.0),
                surfaceElevated: Color(red: 0.945, green: 0.945, blue: 0.953),
                textPrimary: Color(red: 0.080, green: 0.080, blue: 0.090),
                textSecondary: Color(red: 0.360, green: 0.365, blue: 0.385),
                textTertiary: Color(red: 0.420, green: 0.425, blue: 0.445),
                textOnPhoto: Color(red: 0.990, green: 0.990, blue: 0.995),
                textOnPhotoSecondary: Color.white.opacity(0.78),
                accent: Color(red: 0.760, green: 0.500, blue: 0.000),
                confirmPillFill: Color(red: 0.985, green: 0.825, blue: 0.140),
                confirmPillText: Color(red: 0.085, green: 0.085, blue: 0.095),
                glassSelectionFill: Color.black.opacity(0.08),
                segmentedSelectedFill: Color.white,
                activeOrbSurface: Color.white,
                activeOrbIcon: Color(red: 0.080, green: 0.080, blue: 0.090),
                rulerTickActive: Color(red: 0.935, green: 0.720, blue: 0.080),
                rulerTickInactive: Color.black.opacity(0.20),
                padVignette: Color.black.opacity(0.20),
                padBorderTop: Color.white.opacity(0.55),
                padBorderBottom: Color.white.opacity(0.16),
                padDotBase: Color.white,
                padPuckFill: Color.white,
                padPuckStroke: Color.white.opacity(0.70),
                padDefaultRing: Color.white.opacity(0.75),
                padShadow: Color.black.opacity(0.18),
                histogramRed: Color(red: 0.92, green: 0.28, blue: 0.25),
                histogramGreen: Color(red: 0.24, green: 0.74, blue: 0.42),
                histogramBlue: Color(red: 0.22, green: 0.52, blue: 0.94),
                hairline: Color.black.opacity(0.08),
                hairlineStrong: Color.black.opacity(0.16),
                destructive: Color(red: 0.835, green: 0.235, blue: 0.215),
                positive: Color(red: 0.175, green: 0.640, blue: 0.360),
                photoScrimBottom: Color.black.opacity(0.72),
                cropMask: Color.black.opacity(0.54),
                shadowSoft: Color.black.opacity(0.16)
            )

        case .darkGray:
            return LuminaPalette(
                mode: .darkGray,
                preferredColorScheme: .dark,
                canvas: Color(red: 0.095, green: 0.096, blue: 0.105),
                canvasViewport: Color(red: 0.068, green: 0.069, blue: 0.076),
                surface: Color(red: 0.145, green: 0.147, blue: 0.158),
                surfaceElevated: Color(red: 0.195, green: 0.198, blue: 0.212),
                textPrimary: Color(red: 0.975, green: 0.975, blue: 0.985),
                textSecondary: Color.white.opacity(0.70),
                textTertiary: Color.white.opacity(0.54),
                textOnPhoto: Color(red: 0.985, green: 0.985, blue: 0.992),
                textOnPhotoSecondary: Color.white.opacity(0.76),
                accent: Color(red: 0.965, green: 0.765, blue: 0.240),
                confirmPillFill: Color(red: 0.975, green: 0.805, blue: 0.200),
                confirmPillText: Color(red: 0.060, green: 0.055, blue: 0.045),
                glassSelectionFill: Color.white.opacity(0.16),
                segmentedSelectedFill: Color.white.opacity(0.18),
                activeOrbSurface: Color(red: 0.960, green: 0.960, blue: 0.970),
                activeOrbIcon: Color(red: 0.075, green: 0.075, blue: 0.085),
                rulerTickActive: Color(red: 0.965, green: 0.765, blue: 0.240),
                rulerTickInactive: Color.white.opacity(0.24),
                padVignette: Color.black.opacity(0.24),
                padBorderTop: Color.white.opacity(0.45),
                padBorderBottom: Color.white.opacity(0.12),
                padDotBase: Color.white,
                padPuckFill: Color.white,
                padPuckStroke: Color.white.opacity(0.65),
                padDefaultRing: Color.white.opacity(0.72),
                padShadow: Color.black.opacity(0.32),
                histogramRed: Color(red: 0.98, green: 0.36, blue: 0.34),
                histogramGreen: Color(red: 0.32, green: 0.84, blue: 0.50),
                histogramBlue: Color(red: 0.34, green: 0.62, blue: 1.0),
                hairline: Color.white.opacity(0.10),
                hairlineStrong: Color.white.opacity(0.18),
                destructive: Color(red: 0.945, green: 0.355, blue: 0.330),
                positive: Color(red: 0.235, green: 0.760, blue: 0.445),
                photoScrimBottom: Color.black.opacity(0.78),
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
                textPrimary: Color(red: 0.985, green: 0.985, blue: 0.992),
                textSecondary: Color.white.opacity(0.70),
                textTertiary: Color.white.opacity(0.54),
                textOnPhoto: Color(red: 0.990, green: 0.990, blue: 0.996),
                textOnPhotoSecondary: Color.white.opacity(0.75),
                accent: Color(red: 0.975, green: 0.780, blue: 0.255),
                confirmPillFill: Color(red: 0.980, green: 0.815, blue: 0.210),
                confirmPillText: Color(red: 0.045, green: 0.040, blue: 0.032),
                glassSelectionFill: Color.white.opacity(0.17),
                segmentedSelectedFill: Color.white.opacity(0.18),
                activeOrbSurface: Color(red: 0.975, green: 0.975, blue: 0.985),
                activeOrbIcon: Color(red: 0.055, green: 0.055, blue: 0.065),
                rulerTickActive: Color(red: 0.975, green: 0.780, blue: 0.255),
                rulerTickInactive: Color.white.opacity(0.24),
                padVignette: Color.black.opacity(0.28),
                padBorderTop: Color.white.opacity(0.42),
                padBorderBottom: Color.white.opacity(0.12),
                padDotBase: Color.white,
                padPuckFill: Color.white,
                padPuckStroke: Color.white.opacity(0.65),
                padDefaultRing: Color.white.opacity(0.72),
                padShadow: Color.black.opacity(0.45),
                histogramRed: Color(red: 1.0, green: 0.36, blue: 0.34),
                histogramGreen: Color(red: 0.32, green: 0.86, blue: 0.52),
                histogramBlue: Color(red: 0.36, green: 0.64, blue: 1.0),
                hairline: Color.white.opacity(0.10),
                hairlineStrong: Color.white.opacity(0.20),
                destructive: Color(red: 0.960, green: 0.375, blue: 0.345),
                positive: Color(red: 0.255, green: 0.790, blue: 0.465),
                photoScrimBottom: Color.black.opacity(0.84),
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

    /// SF Pro tabular readouts (use with `.monospacedDigit()`).
    public let telemetry = Font.system(.footnote, design: .default, weight: .medium)
    public let telemetrySmall = Font.system(.caption2, design: .default, weight: .semibold)

    /// Photographic Styles 3 exact typography tokens.
    public let editorHeaderTitle = Font.system(size: 13.0, weight: .semibold, design: .default)
    public let familyBadge = Font.system(size: 10.5, weight: .semibold, design: .default)
    public let styleCombinedTitle = Font.system(size: 12.5, weight: .medium, design: .default)
    public let stylePill = Font.system(size: 11.5, weight: .semibold, design: .default)
    public let liveReadoutLabel = Font.system(size: 11.5, weight: .medium, design: .default)
    public let liveReadoutValue = Font.system(size: 12.5, weight: .semibold, design: .default)
    /// Labels under round controls (TEXTURA, AJUSTAR).
    public let orbLabel = Font.system(size: 10.5, weight: .medium, design: .default)
    public let dialReadout = Font.system(size: 20.0, weight: .medium, design: .default)
    public let badgeMicro = Font.system(size: 10.0, weight: .semibold, design: .default)
    public let rulerReadout = Font.system(size: 32.0, weight: .regular, design: .default)

    public let iconSmall = Font.system(size: 12.0, weight: .semibold)
    public let iconMedium = Font.system(size: 14.5, weight: .semibold)
    public let iconOrb = Font.system(size: 15.5, weight: .semibold)
    public let iconTexture = Font.system(size: 19.0, weight: .medium)

    public init() {}
}

public struct LuminaMetrics: Sendable {
    public let spacingXXS: CGFloat = 4
    public let spacingXS: CGFloat = 8
    public let spacingSM: CGFloat = 12
    public let spacingMD: CGFloat = 16
    public let spacingLG: CGFloat = 22
    public let spacingXL: CGFloat = 30

    public let radiusSM: CGFloat = 12
    public let radiusMD: CGFloat = 18
    public let radiusXL: CGFloat = 30

    public let hairline: CGFloat = 0.5
    public let touchTarget: CGFloat = 44
    public let gridGap: CGFloat = 2

    /// Photographic Styles 3 exact calibrated dimensions (matching iPhone 18 Pro / iOS 27).
    public let styleThumbWidth: CGFloat = 52
    public let styleThumbHeight: CGFloat = 50
    public let styleThumbRadius: CGFloat = 10
    public let styleDotSize: CGFloat = 4
    public let styleDividerWidth: CGFloat = 2
    public let styleDividerHeight: CGFloat = 36

    public let padSize: CGFloat = 168
    public let padRadius: CGFloat = 28
    public let padPuckIdle: CGFloat = 10
    public let padPuckDragging: CGFloat = 36

    public let textureOrbSize: CGFloat = 48
    public let textureDividerWidth: CGFloat = 1
    public let textureDividerHeight: CGFloat = 38

    public let editorHeaderHeight: CGFloat = 86
    public let editorWorkspaceHeight: CGFloat = 264
    public let editorControlSize: CGFloat = 38
    public let segmentHeight: CGFloat = 30
    public let rulerHeight: CGFloat = 36

    public let homeHeroHeight: CGFloat = 372
    public let homeStyleCardSize = CGSize(width: 112, height: 140)
    public let projectCardHeight: CGFloat = 200

    /// Tracking of every uppercase label.
    public let labelTracking: CGFloat = 0.8
    public let disabledOpacity: Double = 0.35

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
