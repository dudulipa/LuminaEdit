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

/// Compact one-handed precision adjustment tray organized across Light, Color, and Detail/Texture.
public struct AdjustmentsSheet: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Binding var recipe: EditRecipe
    let onCommit: () -> Void

    @State private var activeGroup: AdjustmentGroup = .light
    @Namespace private var groupNamespace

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
                || recipe.isGrainEnabled
                || recipe.textureMode != .standard
        }
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        VStack(spacing: 10) {
            // Compact Liquid Glass segmented sub-category bar
            HStack(spacing: 4) {
                ForEach(AdjustmentGroup.allCases) { group in
                    let isSelected = (activeGroup == group)
                    Button {
                        Haptics.selection()
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                            activeGroup = group
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if !dynamicTypeSize.isAccessibilitySize {
                                Image(systemName: group.iconName)
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            Text(group.rawValue)
                                .font(theme.typography.captionEmphasized)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            if groupHasEdits(group) {
                                Circle()
                                    .fill(palette.accent)
                                    .frame(width: 4.5, height: 4.5)
                            }
                        }
                        .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(palette.glassSelectionFill)
                                    .matchedGeometryEffect(id: "adjGroupPill", in: groupNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .luminaGlassCapsule(interactive: true)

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
                            range: 0.0...100.0,
                            defaultValue: 50.0,
                            displayMultiplier: 1.0,
                            onCommit: onCommit
                        )

                        // Clean Texture Mode quick selector synced with Photographic Styles 3 Texture
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Textura Óptica")
                                .font(theme.typography.label)
                                .foregroundStyle(recipe.textureMode != .standard ? palette.textPrimary : palette.textSecondary)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(PhotoTextureMode.allCases) { mode in
                                        let selected = (recipe.textureMode == mode)
                                        Button {
                                            Haptics.selection()
                                            recipe.applyTextureMode(mode)
                                            onCommit()
                                        } label: {
                                            Text(mode.displayName)
                                                .font(theme.typography.captionEmphasized)
                                                .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 6)
                                                .background(
                                                    Capsule().fill(selected ? palette.glassSelectionFill : palette.surfaceElevated)
                                                )
                                                .overlay(
                                                    Capsule().strokeBorder(
                                                        selected ? palette.accent : palette.hairline,
                                                        lineWidth: selected ? 1.0 : metrics.hairline
                                                    )
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}
