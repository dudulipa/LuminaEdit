import SwiftUI
import LuminaEditShared

private struct AdjustmentParameter: Identifiable {
    let id: String
    let icon: String
    let keyPath: WritableKeyPath<EditRecipe, Double>
    var range: ClosedRange<Double> = -1...1
    var defaultValue = 0.0
    var displayMultiplier = 100.0
    var decimals = 0
    var unit = ""

    /// -1...1 distance from the default, for the ring around the button.
    func progress(in recipe: EditRecipe) -> Double {
        let value = recipe[keyPath: keyPath]
        let reach = value < defaultValue ? defaultValue - range.lowerBound : range.upperBound - defaultValue
        return reach > 0 ? (value - defaultValue) / reach : 0
    }
}

private enum AdjustmentGroup: String, CaseIterable, Identifiable {
    case light = "Luz"
    case color = "Cor"
    case detail = "Detalhe"

    var id: String { rawValue }

    var parameters: [AdjustmentParameter] {
        switch self {
        case .light:
            return [
                AdjustmentParameter(id: "Exposição", icon: "plusminus.circle", keyPath: \.exposure, range: -3...3, displayMultiplier: 1, decimals: 2, unit: " EV"),
                AdjustmentParameter(id: "Contraste", icon: "circle.lefthalf.filled", keyPath: \.contrast),
                AdjustmentParameter(id: "Altas Luzes", icon: "circle.tophalf.filled", keyPath: \.highlights),
                AdjustmentParameter(id: "Sombras", icon: "circle.bottomhalf.filled", keyPath: \.shadows),
                AdjustmentParameter(id: "Brancos", icon: "circle", keyPath: \.whites),
                AdjustmentParameter(id: "Pretos", icon: "circle.fill", keyPath: \.blacks)
            ]
        case .color:
            return [
                AdjustmentParameter(id: "Temperatura", icon: "thermometer.medium", keyPath: \.temperature),
                AdjustmentParameter(id: "Matiz", icon: "drop.halffull", keyPath: \.tint),
                AdjustmentParameter(id: "Vibração", icon: "sparkles", keyPath: \.vibrance),
                AdjustmentParameter(id: "Saturação", icon: "drop.fill", keyPath: \.saturation)
            ]
        case .detail:
            return [
                AdjustmentParameter(id: "Nitidez", icon: "triangle", keyPath: \.sharpness, range: 0...1),
                AdjustmentParameter(id: "Vinheta", icon: "camera.aperture", keyPath: \.vignette),
                AdjustmentParameter(id: "Grão", icon: "circle.grid.3x3.fill", keyPath: \.grainAmount, range: 0...1),
                AdjustmentParameter(id: "Tamanho", icon: "circle.grid.2x2", keyPath: \.grainSize, range: 0...100, defaultValue: 50, displayMultiplier: 1)
            ]
        }
    }
}

/// Luz / Cor / Detalhe: pick a parameter, turn one dial. Textures live only in Estilos › TEXTURA.
struct AdjustmentsSheet: View {
    @Environment(ThemeManager.self) private var theme

    @Binding var recipe: EditRecipe
    let onCommit: () -> Void

    @State private var group: AdjustmentGroup = .light
    @State private var selectedID = "Exposição"

    private var selected: AdjustmentParameter {
        group.parameters.first(where: { $0.id == selectedID }) ?? group.parameters[0]
    }

    var body: some View {
        let metrics = theme.metrics
        let parameter = selected

        VStack(spacing: metrics.spacingSM) {
            LuminaSegmentedControl(
                items: AdjustmentGroup.allCases,
                selection: $group,
                title: \.rawValue,
                hasIndicator: { group in group.parameters.contains { abs($0.progress(in: recipe)) > 0.004 } }
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: metrics.spacingXS) {
                    ForEach(group.parameters) { item in
                        parameterButton(item, isSelected: item.id == parameter.id)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .scrollClipDisabled()
            .defaultScrollAnchor(.center, for: .alignment)

            PrecisionDial(
                title: parameter.id,
                value: $recipe[dynamicMember: parameter.keyPath],
                range: parameter.range,
                defaultValue: parameter.defaultValue,
                displayMultiplier: parameter.displayMultiplier,
                decimals: parameter.decimals,
                unit: parameter.unit,
                onCommit: onCommit
            )
            // A fresh dial per parameter: no drag state or number animation carries over
            .id(parameter.id)
        }
    }

    private func parameterButton(_ item: AdjustmentParameter, isSelected: Bool) -> some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let progress = item.progress(in: recipe)

        return Button {
            Haptics.selection()
            withAnimation(.snappy(duration: 0.22)) {
                selectedID = item.id
            }
        } label: {
            VStack(spacing: metrics.spacingXXS) {
                Image(systemName: item.icon)
                    .font(theme.typography.iconOrb)
                    .foregroundStyle(isSelected ? palette.activeOrbIcon : palette.textPrimary)
                    .frame(width: metrics.touchTarget, height: metrics.touchTarget)
                    .luminaOrb(isActive: isSelected)
                    .overlay {
                        Circle()
                            .trim(from: 0, to: abs(progress))
                            .stroke(palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .scaleEffect(x: progress < 0 ? -1 : 1)
                            .padding(-2)
                            .opacity(abs(progress) > 0.004 ? 1 : 0)
                    }
                Text(item.id)
                    .font(theme.typography.orbLabel)
                    .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(minWidth: 62)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.id)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
