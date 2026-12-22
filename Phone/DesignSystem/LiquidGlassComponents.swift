import SwiftUI
import UIKit

public extension View {
    // `nonisolated` because the PhotosPicker label closure is not on the main actor
    /// Native iOS 26 Liquid Glass. Never add an opaque fill behind it: the glass needs the content to refract.
    nonisolated func luminaGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        glassEffect(.regular.interactive(interactive), in: shape)
    }

    nonisolated func luminaGlassCapsule(interactive: Bool = false) -> some View {
        luminaGlass(in: Capsule(), interactive: interactive)
    }

    nonisolated func luminaGlassCard(cornerRadius: CGFloat, interactive: Bool = false) -> some View {
        luminaGlass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), interactive: interactive)
    }

    /// Round control used by TEXTURA and AJUSTAR: glass at rest, solid high-contrast disc when active.
    internal func luminaOrb(isActive: Bool) -> some View {
        modifier(LuminaOrbModifier(isActive: isActive))
    }
}

private struct LuminaOrbModifier: ViewModifier {
    @Environment(ThemeManager.self) private var theme
    let isActive: Bool

    func body(content: Content) -> some View {
        if isActive {
            content.background(theme.palette.activeOrbSurface, in: Circle())
        } else {
            content.luminaGlass(in: Circle(), interactive: true)
        }
    }
}

/// Glass capsule with one sliding selection. Used by PALETA | TEXTURA, Luz | Cor | Detalhe and HEIC | JPEG.
struct LuminaSegmentedControl<Item: Identifiable & Equatable>: View {
    @Environment(ThemeManager.self) private var theme

    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    var hasIndicator: (Item) -> Bool = { _ in false }

    @Namespace private var namespace

    var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        HStack(spacing: 2) {
            ForEach(items) { item in
                let isSelected = item == selection
                Button {
                    guard !isSelected else { return }
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.26)) {
                        selection = item
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(title(item))
                            .font(theme.typography.stylePill)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if hasIndicator(item) {
                            Circle()
                                .fill(palette.accent)
                                .frame(width: metrics.styleDotSize, height: metrics.styleDotSize)
                        }
                    }
                    .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: metrics.segmentHeight)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(palette.segmentedSelectedFill)
                                .matchedGeometryEffect(id: "selection", in: namespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .luminaGlassCapsule(interactive: true)
    }
}

/// Circular 44pt native Liquid Glass icon orb for top bars and floating thumb actions.
public struct LuminaGlassIconOrb: View {
    @Environment(ThemeManager.self) private var theme

    let systemName: String
    let accessibilityLabel: String
    let size: CGFloat?
    let isActive: Bool
    let isDisabled: Bool
    let action: () -> Void

    public init(
        systemName: String,
        accessibilityLabel: String,
        size: CGFloat? = nil,
        isActive: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.accessibilityLabel = accessibilityLabel
        self.size = size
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
                .font(theme.typography.iconOrb)
                .foregroundStyle(palette.textPrimary)
                .opacity(isDisabled ? metrics.disabledOpacity : 1)
                .frame(width: size ?? metrics.touchTarget, height: size ?? metrics.touchTarget)
                .overlay(alignment: .bottom) {
                    if isActive {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: metrics.styleDotSize, height: metrics.styleDotSize)
                            .padding(.bottom, 4)
                    }
                }
                .contentShape(Circle())
                .luminaGlass(in: Circle(), interactive: !isDisabled)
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
            HStack(spacing: 6) {
                if let systemName {
                    Image(systemName: systemName)
                        .font(theme.typography.label)
                }
                Text(title)
                    .font(theme.typography.label)
                    .lineLimit(1)
            }
            .foregroundStyle(prominent ? palette.confirmPillText : palette.textPrimary)
            .padding(.horizontal, metrics.spacingMD)
            .frame(minHeight: metrics.touchTarget)
            .background {
                if prominent {
                    Capsule().fill(palette.confirmPillFill)
                }
            }
            .contentShape(Capsule())
            .modifier(ProminentOrGlassModifier(prominent: prominent, interactive: !isDisabled))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? metrics.disabledOpacity : 1.0)
    }
}

private struct ProminentOrGlassModifier: ViewModifier {
    let prominent: Bool
    let interactive: Bool

    func body(content: Content) -> some View {
        if prominent {
            content
        } else {
            content.luminaGlassCapsule(interactive: interactive)
        }
    }
}

/// Small glass tag floating over a photo (`ORIGINAL`, `DOURADO + PELE SUAVE`).
public struct LuminaPhotoBadge: View {
    @Environment(ThemeManager.self) private var theme

    let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .font(theme.typography.telemetrySmall)
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(theme.palette.textOnPhoto)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .luminaGlassCapsule()
            // Photos are dark or light regardless of the theme: keep dark glass under white text
            .environment(\.colorScheme, .dark)
    }
}

/// Clean section heading with optional trailing metadata or button.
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
        generator.impactOccurred(intensity: 0.85)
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
