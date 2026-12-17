import SwiftUI
import LuminaEditShared

private enum AdjustmentGroup: String, CaseIterable, Identifiable {
    case light = "Luz"
    case color = "Cor"
    case detail = "Detalhe"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .light: return "sun.max"
        case .color: return "paintpalette"
        case .detail: return "sparkle.magnifyingglass"
        }
    }
}

/// One-handed precision adjustment tray organized across Light, Color, and Detail.
public struct AdjustmentsSheet: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Binding var recipe: EditRecipe
    let onCommit: () -> Void

    @State private var activeGroup: AdjustmentGroup = .light

    public init(recipe: Binding<EditRecipe>, onCommit: @escaping () -> Void) {
        self._recipe = recipe
        self.onCommit = onCommit
    }

    private func groupHasEdits(_ group: AdjustmentGroup) -> Bool {
        let eps = 0.004
        switch group {
        case .light:
            return abs(recipe.exposure) > eps
                || abs(recipe.contrast) > eps
                || abs(recipe.highlights) > eps
                || abs(recipe.shadows) > eps
                || abs(recipe.whites) > eps
                || abs(recipe.blacks) > eps
        case .color:
            return abs(recipe.temperature) > eps
                || abs(recipe.tint) > eps
                || abs(recipe.vibrance) > eps
                || abs(recipe.saturation) > eps
        case .detail:
            return recipe.sharpness > eps
                || abs(recipe.vignette) > eps
                || recipe.grainAmount > eps
        }
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        VStack(spacing: metrics.spacingSM) {
            // Sub-category capsule bar
            HStack(spacing: metrics.spacingXS) {
                ForEach(AdjustmentGroup.allCases) { group in
                    let isSelected = (activeGroup == group)
                    Button {
                        Haptics.selection()
                        withAnimation(.snappy(duration: 0.20)) {
                            activeGroup = group
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if !dynamicTypeSize.isAccessibilitySize {
                                Image(systemName: group.iconName)
                                    .font(theme.typography.captionEmphasized)
                            }
                            Text(group.rawValue)
                                .font(theme.typography.captionEmphasized)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            if groupHasEdits(group) {
                                Circle()
                                    .fill(palette.accent)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            Capsule().fill(isSelected ? palette.accentSoft : palette.surfaceElevated)
                        )
                        .overlay(
                            Capsule().strokeBorder(isSelected ? palette.accent.opacity(0.35) : palette.hairline, lineWidth: metrics.hairline)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Scrollable precision sliders
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: metrics.spacingSM) {
                    switch activeGroup {
                    case .light:
                        HapticSlider(
                            title: "Exposição",
                            value: $recipe.exposure,
                            range: -3.0...3.0,
                            defaultValue: 0.0,
                            unitSuffix: " EV",
                            displayMultiplier: 1.0,
                            decimals: 2,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Contraste",
                            value: $recipe.contrast,
                            range: -1.0...1.0,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Altas Luzes",
                            value: $recipe.highlights,
                            range: -1.0...1.0,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Sombras",
                            value: $recipe.shadows,
                            range: -1.0...1.0,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Brancos",
                            value: $recipe.whites,
                            range: -1.0...1.0,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Pretos",
                            value: $recipe.blacks,
                            range: -1.0...1.0,
                            onCommit: onCommit
                        )

                    case .color:
                        HapticSlider(
                            title: "Temperatura",
                            value: $recipe.temperature,
                            range: -1.0...1.0,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Matiz",
                            value: $recipe.tint,
                            range: -1.0...1.0,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Vibração",
                            value: $recipe.vibrance,
                            range: -1.0...1.0,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Saturação",
                            value: $recipe.saturation,
                            range: -1.0...1.0,
                            onCommit: onCommit
                        )

                    case .detail:
                        HapticSlider(
                            title: "Nitidez",
                            value: $recipe.sharpness,
                            range: 0.0...1.0,
                            defaultValue: 0.0,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Vinheta Óptica",
                            value: $recipe.vignette,
                            range: -1.0...1.0,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Grão Inteligente",
                            value: $recipe.grainAmount,
                            range: 0.0...1.0,
                            defaultValue: 0.0,
                            onCommit: onCommit
                        )
                        HapticSlider(
                            title: "Tamanho do Grão",
                            value: $recipe.grainSize,
                            range: 0.0...1.0,
                            defaultValue: 0.35,
                            onCommit: onCommit
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}
