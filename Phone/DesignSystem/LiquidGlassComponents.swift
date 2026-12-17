import SwiftUI
import UIKit

/// Native iOS 26 Liquid Glass surface modifier with clean optical hairline and fallback.
public struct LuminaGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    @Environment(ThemeManager.self) private var theme

    let shape: S
    let interactive: Bool
    let tint: Color?

    public nonisolated init(shape: S, interactive: Bool, tint: Color?) {
        self.shape = shape
        self.interactive = interactive
        self.tint = tint
    }

    public func body(content: Content) -> some View {
        let palette = theme.palette
        let metrics = theme.metrics

        if #available(iOS 26.0, *) {
            let baseGlass: Glass = {
                var g = Glass.regular
                if let tint {
                    g = g.tint(tint)
                }
                if interactive {
                    g = g.interactive()
                }
                return g
            }()
            content
                .glassEffect(baseGlass, in: shape)
                .overlay(
                    shape
                        .strokeBorder(palette.hairline, lineWidth: metrics.hairline)
                        .allowsHitTesting(false)
                )
        } else {
            content
                .background(palette.glassFallbackTint, in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape
                        .strokeBorder(palette.hairlineStrong, lineWidth: metrics.hairline)
                        .allowsHitTesting(false)
                )
        }
    }
}

public extension View {
    nonisolated func luminaGlass<S: InsettableShape>(
        in shape: S,
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(LuminaGlassSurfaceModifier(shape: shape, interactive: interactive, tint: tint))
    }

    nonisolated func luminaGlassCapsule(interactive: Bool = false, tint: Color? = nil) -> some View {
        luminaGlass(in: Capsule(), interactive: interactive, tint: tint)
    }

    nonisolated func luminaGlassCard(cornerRadius: CGFloat, interactive: Bool = false, tint: Color? = nil) -> some View {
        luminaGlass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), interactive: interactive, tint: tint)
    }
}

/// Wrapper for iOS 26 `GlassEffectContainer` so sibling floating glass controls morph smoothly.
public struct LuminaGlassGroup<Content: View>: View {
    let spacing: CGFloat?
    let content: () -> Content

    public init(spacing: CGFloat? = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

/// Circular 44pt Liquid Glass icon orb for top bars and floating thumb actions.
public struct LuminaGlassIconOrb: View {
    @Environment(ThemeManager.self) private var theme

    let systemName: String
    let accessibilityLabel: String
    let isActive: Bool
    let isDisabled: Bool
    let action: () -> Void

    public init(
        systemName: String,
        accessibilityLabel: String,
        isActive: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.accessibilityLabel = accessibilityLabel
        self.isActive = isActive
        self.isDisabled = isDisabled
        self.action = action
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        Button {
            Haptics.lightTap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(theme.typography.bodyEmphasized)
                .foregroundStyle(isDisabled ? palette.textTertiary : (isActive ? palette.accent : palette.textPrimary))
                .frame(width: metrics.touchTarget, height: metrics.touchTarget)
                .contentShape(Circle())
                .luminaGlass(in: Circle(), interactive: !isDisabled, tint: isActive ? palette.accentSoft : nil)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Capsule Liquid Glass pill button for primary & secondary actions.
public struct LuminaGlassPillButton: View {
    @Environment(ThemeManager.self) private var theme

    let title: String
    let systemName: String?
    let prominent: Bool
    let isDisabled: Bool
    let action: () -> Void

    public init(
        _ title: String,
        systemName: String? = nil,
        prominent: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemName = systemName
        self.prominent = prominent
        self.isDisabled = isDisabled
        self.action = action
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        Button {
            if prominent {
                Haptics.mediumTap()
            } else {
                Haptics.lightTap()
            }
            action()
        } label: {
            HStack(spacing: metrics.spacingXS) {
                if let systemName {
                    Image(systemName: systemName)
                        .font(theme.typography.label)
                }
                Text(title)
                    .font(theme.typography.label)
                    .lineLimit(1)
            }
            .foregroundStyle(prominent ? palette.textOnAccent : palette.textPrimary)
            .padding(.horizontal, metrics.spacingMD)
            .frame(minHeight: metrics.touchTarget)
            .background {
                if prominent {
                    Capsule().fill(palette.accent)
                }
            }
            .luminaGlassCapsule(interactive: !isDisabled, tint: prominent ? palette.accent.opacity(0.85) : nil)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
    }
}

/// Minimalist camera-viewfinder telemetry tag (`4032 × 3024`, `ORIGINAL`, `+0.4 EV`).
public struct LuminaTelemetryBadge: View {
    @Environment(ThemeManager.self) private var theme

    let text: String
    let emphasized: Bool
    let overPhoto: Bool

    public init(_ text: String, emphasized: Bool = false, overPhoto: Bool = false) {
        self.text = text
        self.emphasized = emphasized
        self.overPhoto = overPhoto
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        Text(text)
            .font(theme.typography.telemetrySmall)
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(
                emphasized
                    ? palette.accent
                    : (overPhoto ? palette.textOnPhoto : palette.textSecondary)
            )
            .padding(.horizontal, metrics.spacingXS)
            .padding(.vertical, metrics.spacingXXS)
            .background(
                Capsule().fill(
                    overPhoto
                        ? palette.photoScrimBottom.opacity(0.75)
                        : (emphasized ? palette.accentSoft : palette.surfaceElevated)
                )
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        overPhoto ? Color.white.opacity(0.18) : palette.hairline,
                        lineWidth: metrics.hairline
                    )
            )
    }
}

/// Editorial section heading with optional trailing metadata or button.
public struct LuminaSectionHeader<Trailing: View>: View {
    @Environment(ThemeManager.self) private var theme

    let title: String
    let subtitle: String?
    let trailing: () -> Trailing

    public init(
        _ title: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        HStack(alignment: .firstTextBaseline, spacing: metrics.spacingSM) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.typography.sectionTitle)
                    .foregroundStyle(palette.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(theme.typography.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer(minLength: metrics.spacingXS)
            trailing()
        }
    }
}

/// Centralized lightweight haptics utility.
@MainActor
public enum Haptics {
    public static func lightTap() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred(intensity: 0.7)
    }

    public static func mediumTap() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred(intensity: 0.85)
    }

    public static func detent() {
        let generator = UIImpactFeedbackGenerator(style: .rigid)
        generator.impactOccurred(intensity: 0.9)
    }

    public static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }

    public static func success() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
    }
}
