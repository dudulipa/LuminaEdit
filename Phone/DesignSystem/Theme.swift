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
    public let surfaceSubtle: Color

    public let textPrimary: Color
    public let textSecondary: Color
    public let textTertiary: Color
    public let textOnAccent: Color
    public let textOnPhoto: Color
    public let textOnPhotoSecondary: Color

    /// Studio accent for active CTAs, indicators, and rulers.
    public let accent: Color
    public let accentSoft: Color
    /// Authentic iOS 27 yellow-gold `OK` / confirm capsule fill & high-contrast ink.
    public let confirmPillFill: Color
    public let confirmPillText: Color
    public let confirmPillDisabledFill: Color

    /// Crisp translucent selection highlight inside native Liquid Glass capsules.
    public let glassSelectionFill: Color
    public let segmentedSelectedFill: Color
    public let familyBadgeFill: Color
    public let personalizePillFill: Color

    /// Elevated high-contrast circular surface for active Texture / Grain buttons.
    public let activeOrbSurface: Color
    public let activeOrbIcon: Color
    public let inactiveOrbSurface: Color

    /// Ruler & intensity tick indicators.
    public let rulerTickActive: Color
    public let rulerTickInactive: Color
    public let rulerNeedle: Color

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
                canvas: Color(red: 0.976, green: 0.976, blue: 0.980),
                canvasViewport: Color(red: 0.976, green: 0.976, blue: 0.980),
                surface: Color(red: 1.0, green: 1.0, blue: 1.0),
                surfaceElevated: Color(red: 0.945, green: 0.945, blue: 0.953),
                surfaceSubtle: Color(red: 0.895, green: 0.895, blue: 0.908),
                textPrimary: Color(red: 0.080, green: 0.080, blue: 0.090),
                textSecondary: Color(red: 0.420, green: 0.425, blue: 0.445),
                textTertiary: Color(red: 0.620, green: 0.625, blue: 0.648),
                textOnAccent: Color(red: 0.080, green: 0.075, blue: 0.060),
                textOnPhoto: Color(red: 0.990, green: 0.990, blue: 0.995),
                textOnPhotoSecondary: Color.white.opacity(0.78),
                accent: Color(red: 0.890, green: 0.650, blue: 0.090),
                accentSoft: Color(red: 0.890, green: 0.650, blue: 0.090).opacity(0.14),
                confirmPillFill: Color(red: 0.985, green: 0.825, blue: 0.140),
                confirmPillText: Color(red: 0.085, green: 0.085, blue: 0.095),
                confirmPillDisabledFill: Color.black.opacity(0.06),
                glassSelectionFill: Color.black.opacity(0.08),
                segmentedSelectedFill: Color.white,
                familyBadgeFill: Color.black.opacity(0.045),
                personalizePillFill: Color.black.opacity(0.20),
                activeOrbSurface: Color.white,
                activeOrbIcon: Color(red: 0.080, green: 0.080, blue: 0.090),
                inactiveOrbSurface: Color.black.opacity(0.055),
                rulerTickActive: Color(red: 0.935, green: 0.720, blue: 0.080),
                rulerTickInactive: Color.black.opacity(0.20),
                rulerNeedle: Color(red: 0.935, green: 0.720, blue: 0.080),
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
                photoScrimTop: Color.black.opacity(0.28),
                photoScrimBottom: Color.black.opacity(0.72),
                glassFallbackTint: Color.white.opacity(0.78),
                overlayStroke: Color.white.opacity(0.45),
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
                surfaceSubtle: Color(red: 0.245, green: 0.248, blue: 0.265),
                textPrimary: Color(red: 0.975, green: 0.975, blue: 0.985),
                textSecondary: Color.white.opacity(0.64),
                textTertiary: Color.white.opacity(0.42),
                textOnAccent: Color(red: 0.060, green: 0.055, blue: 0.045),
                textOnPhoto: Color(red: 0.985, green: 0.985, blue: 0.992),
                textOnPhotoSecondary: Color.white.opacity(0.76),
                accent: Color(red: 0.965, green: 0.765, blue: 0.240),
                accentSoft: Color(red: 0.965, green: 0.765, blue: 0.240).opacity(0.16),
                confirmPillFill: Color(red: 0.975, green: 0.805, blue: 0.200),
                confirmPillText: Color(red: 0.060, green: 0.055, blue: 0.045),
                confirmPillDisabledFill: Color.white.opacity(0.10),
                glassSelectionFill: Color.white.opacity(0.16),
                segmentedSelectedFill: Color.white.opacity(0.18),
                familyBadgeFill: Color.white.opacity(0.10),
                personalizePillFill: Color.white.opacity(0.16),
                activeOrbSurface: Color(red: 0.960, green: 0.960, blue: 0.970),
                activeOrbIcon: Color(red: 0.075, green: 0.075, blue: 0.085),
                inactiveOrbSurface: Color.white.opacity(0.09),
                rulerTickActive: Color(red: 0.965, green: 0.765, blue: 0.240),
                rulerTickInactive: Color.white.opacity(0.24),
                rulerNeedle: Color(red: 0.975, green: 0.800, blue: 0.260),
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
                textSecondary: Color.white.opacity(0.64),
                textTertiary: Color.white.opacity(0.40),
                textOnAccent: Color(red: 0.045, green: 0.040, blue: 0.032),
                textOnPhoto: Color(red: 0.990, green: 0.990, blue: 0.996),
                textOnPhotoSecondary: Color.white.opacity(0.75),
                accent: Color(red: 0.975, green: 0.780, blue: 0.255),
                accentSoft: Color(red: 0.975, green: 0.780, blue: 0.255).opacity(0.18),
                confirmPillFill: Color(red: 0.980, green: 0.815, blue: 0.210),
                confirmPillText: Color(red: 0.045, green: 0.040, blue: 0.032),
                confirmPillDisabledFill: Color.white.opacity(0.10),
                glassSelectionFill: Color.white.opacity(0.17),
                segmentedSelectedFill: Color.white.opacity(0.18),
                familyBadgeFill: Color.white.opacity(0.10),
                personalizePillFill: Color.white.opacity(0.15),
                activeOrbSurface: Color(red: 0.975, green: 0.975, blue: 0.985),
                activeOrbIcon: Color(red: 0.055, green: 0.055, blue: 0.065),
                inactiveOrbSurface: Color.white.opacity(0.08),
                rulerTickActive: Color(red: 0.975, green: 0.780, blue: 0.255),
                rulerTickInactive: Color.white.opacity(0.24),
                rulerNeedle: Color(red: 0.980, green: 0.815, blue: 0.270),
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

    /// SF Pro tabular readouts (use with `.monospacedDigit()`).
    public let telemetry = Font.system(.footnote, design: .default, weight: .medium)
    public let telemetrySmall = Font.system(.caption2, design: .default, weight: .semibold)
    public let telemetryLarge = Font.system(.callout, design: .default, weight: .semibold)

    /// Photographic Styles 3 exact typography tokens.
    public let editorHeaderTitle = Font.system(size: 13.0, weight: .semibold, design: .default)
    public let familyBadge = Font.system(size: 10.5, weight: .semibold, design: .default)
    public let styleCombinedTitle = Font.system(size: 12.5, weight: .medium, design: .default)
    public let stylePill = Font.system(size: 11.5, weight: .semibold, design: .default)
    public let liveReadoutLabel = Font.system(size: 11.5, weight: .medium, design: .default)
    public let liveReadoutValue = Font.system(size: 12.5, weight: .semibold, design: .default)
    public let textureButtonLabel = Font.system(size: 9.2, weight: .medium, design: .default)
    public let textureButtonLabelActive = Font.system(size: 9.2, weight: .bold, design: .default)
    public let padAxis = Font.system(size: 9.0, weight: .semibold, design: .default)
    public let badgeMicro = Font.system(size: 10.0, weight: .semibold, design: .default)
    public let rulerReadout = Font.system(size: 32.0, weight: .regular, design: .default)
    public let emptyStateIcon = Font.system(size: 36.0, weight: .light)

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

    /// Photographic Styles 3 exact calibrated dimensions (matching iPhone 18 Pro / iOS 27).
    public let styleThumbWidth: CGFloat = 50
    public let styleThumbHeight: CGFloat = 56
    public let styleThumbRadius: CGFloat = 10
    public let styleDotSize: CGFloat = 4
    public let styleDividerWidth: CGFloat = 2
    public let styleDividerHeight: CGFloat = 36

    public let padSize: CGFloat = 176
    public let padRadius: CGFloat = 28
    public let padPuckIdle: CGFloat = 10
    public let padPuckDragging: CGFloat = 36

    public let textureOrbSize: CGFloat = 48
    public let textureDividerWidth: CGFloat = 1
    public let textureDividerHeight: CGFloat = 38

    public let editorHeaderHeight: CGFloat = 108
    public let editorStylesWorkspaceHeight: CGFloat = 276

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
