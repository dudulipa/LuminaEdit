import SwiftUI
import LuminaEditShared

/// Photographic Styles 3 interactive 2D Tone × Color Pad with live reactive MeshGradient,
/// 16 Undertone/Mood styles, Palette intensity, Texture Mode, and Smart Grain.
public struct StylesPad2DView: View {
    @Environment(ThemeManager.self) private var theme

    @Binding var recipe: EditRecipe
    let onCommit: () -> Void

    @State private var activeCategory: PhotographicStyleCategory
    @State private var isDraggingPad = false
    @State private var hitOriginDetent = false

    public init(recipe: Binding<EditRecipe>, onCommit: @escaping () -> Void) {
        self._recipe = recipe
        self.onCommit = onCommit
        self._activeCategory = State(initialValue: recipe.wrappedValue.styleID.category)
    }

    private var stylesForCategory: [PhotographicStyleID] {
        switch activeCategory {
        case .undertone: return PhotographicStyleID.undertones
        case .mood: return PhotographicStyleID.moods
        }
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: metrics.spacingSM) {
                // Category switcher + active style readout
                HStack(spacing: metrics.spacingXS) {
                    ForEach(PhotographicStyleCategory.allCases, id: \.self) { category in
                        let selected = (activeCategory == category)
                        Button {
                            Haptics.selection()
                            withAnimation(.snappy(duration: 0.2)) {
                                activeCategory = category
                            }
                        } label: {
                            Text(category.displayName)
                                .font(theme.typography.captionEmphasized)
                                .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                                .padding(.horizontal, metrics.spacingSM)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule().fill(selected ? palette.accentSoft : palette.surfaceElevated)
                                )
                                .overlay(
                                    Capsule().strokeBorder(selected ? palette.accent.opacity(0.35) : palette.hairline, lineWidth: metrics.hairline)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 4)

                    LuminaTelemetryBadge(
                        String(format: "T %+.0f  C %+.0f", recipe.styleTone * 100, recipe.styleColor * 100),
                        emphasized: abs(recipe.styleTone) > 0.01 || abs(recipe.styleColor) > 0.01
                    )
                }

                // Horizontal 8-style strip (16 total across Undertones + Moods)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: metrics.spacingXS) {
                        ForEach(stylesForCategory) { style in
                            let isSelected = (recipe.styleID == style)
                            let profile = style.profile
                            Button {
                                Haptics.selection()
                                recipe.styleID = style
                                recipe.styleTone = profile.defaultTone
                                recipe.styleColor = profile.defaultColor
                                recipe.stylePalette = profile.defaultPalette
                                onCommit()
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(profile.meshPalette[4].swiftUIColor)
                                        .frame(width: 12, height: 12)
                                        .overlay(
                                            Circle().strokeBorder(
                                                isSelected ? palette.accent : Color.white.opacity(0.35),
                                                lineWidth: isSelected ? 1.5 : 0.75
                                            )
                                        )

                                    Text(profile.shortName)
                                        .font(theme.typography.captionEmphasized)
                                        .lineLimit(1)
                                }
                                .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule().fill(isSelected ? palette.accentSoft : palette.surfaceElevated)
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        isSelected ? palette.accent : palette.hairline,
                                        lineWidth: isSelected ? 1.0 : metrics.hairline
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 1)
                }

                // 2D Tone (Y) x Color (X) Interactive Pad + Companion Controls
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: metrics.spacingSM) {
                        toneColorPad2D
                            .frame(width: 158, height: 158)

                        companionStyleControls
                            .frame(maxWidth: .infinity)
                    }

                    VStack(spacing: metrics.spacingSM) {
                        toneColorPad2D
                            .frame(height: 176)
                            .frame(maxWidth: .infinity)

                        companionStyleControls
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Reactive MeshGradient 2D Pad

    private var toneColorPad2D: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let meshColors = recipe.styleID.profile.meshPalette.map(\.swiftUIColor)

        // Normalized reticle coordinates (0...1)
        let normX = Float((recipe.styleColor + 1.0) * 0.5)
        let normY = Float((1.0 - recipe.styleTone) * 0.5)

        // Subtle reactive mesh center warp tracking the user's finger
        let cx = min(max(0.35 + normX * 0.30, 0.25), 0.75)
        let cy = min(max(0.35 + normY * 0.30, 0.25), 0.75)

        let points: [SIMD2<Float>] = [
            [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
            [0.0, 0.5], [cx, cy],   [1.0, 0.5],
            [0.0, 1.0], [0.5, 1.0], [1.0, 1.0]
        ]

        return GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let h = max(geo.size.height, 1)
            let reticleX = CGFloat(normX) * w
            let reticleY = CGFloat(normY) * h

            ZStack {
                MeshGradient(width: 3, height: 3, points: points, colors: meshColors)

                // Precision optical grid (4x4 subtle darkroom reticle lines)
                Canvas { context, size in
                    let gridColor = Color.white.opacity(0.18)
                    for step in 1..<4 {
                        let fx = size.width * CGFloat(step) / 4.0
                        let fy = size.height * CGFloat(step) / 4.0
                        let isCenter = (step == 2)
                        let width: CGFloat = isCenter ? 0.9 : 0.5
                        let opacity: Double = isCenter ? 0.36 : 0.14

                        var vPath = Path()
                        vPath.move(to: CGPoint(x: fx, y: 0))
                        vPath.addLine(to: CGPoint(x: fx, y: size.height))
                        context.stroke(vPath, with: .color(gridColor.opacity(opacity / 0.18)), lineWidth: width)

                        var hPath = Path()
                        hPath.move(to: CGPoint(x: 0, y: fy))
                        hPath.addLine(to: CGPoint(x: size.width, y: fy))
                        context.stroke(hPath, with: .color(gridColor.opacity(opacity / 0.18)), lineWidth: width)
                    }
                }
                .allowsHitTesting(false)

                // Center origin dot (0, 0)
                Circle()
                    .strokeBorder(Color.white.opacity(0.55), lineWidth: 1)
                    .frame(width: 8, height: 8)
                    .position(x: w * 0.5, y: h * 0.5)
                    .allowsHitTesting(false)

                // Minimal axis cues
                VStack {
                    Text("TOM +")
                        .font(theme.typography.padAxis)
                        .foregroundStyle(palette.textOnPhoto.opacity(0.80))
                    Spacer()
                    Text("TOM −")
                        .font(theme.typography.padAxis)
                        .foregroundStyle(palette.textOnPhoto.opacity(0.80))
                }
                .padding(.vertical, 6)
                .allowsHitTesting(false)

                HStack {
                    Text("−")
                        .font(theme.typography.padAxis)
                        .foregroundStyle(palette.textOnPhoto.opacity(0.75))
                    Spacer()
                    Text("+")
                        .font(theme.typography.padAxis)
                        .foregroundStyle(palette.textOnPhoto.opacity(0.75))
                }
                .padding(.horizontal, 7)
                .allowsHitTesting(false)

                // Floating optical control puck
                Circle()
                    .fill(Color.white.opacity(0.94))
                    .frame(width: isDraggingPad ? 22 : 18, height: isDraggingPad ? 22 : 18)
                    .overlay(
                        Circle()
                            .strokeBorder(palette.accent, lineWidth: 2.5)
                    )
                    .shadow(color: Color.black.opacity(0.45), radius: 5, y: 2)
                    .position(x: reticleX, y: reticleY)
                    .animation(.interactiveSpring(response: 0.16, dampingFraction: 0.8), value: isDraggingPad)
            }
            .clipShape(RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous)
                    .strokeBorder(palette.hairlineStrong, lineWidth: metrics.hairline)
            )
            .contentShape(RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDraggingPad = true
                        let rawX = min(max(Double(drag.location.x / w) * 2.0 - 1.0, -1.0), 1.0)
                        let rawY = min(max(1.0 - Double(drag.location.y / h) * 2.0, -1.0), 1.0)

                        // Magnetic center detent at (0, 0)
                        if hypot(rawX, rawY) < 0.085 {
                            recipe.styleColor = 0.0
                            recipe.styleTone = 0.0
                            if !hitOriginDetent {
                                Haptics.detent()
                                hitOriginDetent = true
                            }
                        } else {
                            hitOriginDetent = false
                            recipe.styleColor = rawX
                            recipe.styleTone = rawY
                        }
                    }
                    .onEnded { _ in
                        isDraggingPad = false
                        hitOriginDetent = false
                        onCommit()
                    }
            )
            .onTapGesture(count: 2) {
                Haptics.detent()
                let profile = recipe.styleID.profile
                recipe.styleTone = profile.defaultTone
                recipe.styleColor = profile.defaultColor
                onCommit()
            }
        }
        .accessibilityLabel("Pad 2D de Tom e Cor")
        .accessibilityValue("Tom \(Int(recipe.styleTone * 100)), Cor \(Int(recipe.styleColor * 100))")
    }

    private var companionStyleControls: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(alignment: .leading, spacing: metrics.spacingXS) {
            Text(recipe.styleID.profile.subtitle)
                .font(theme.typography.caption)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(2)

            HapticSlider(
                title: "Paleta",
                value: $recipe.stylePalette,
                range: 0.0...1.0,
                defaultValue: recipe.styleID.profile.defaultPalette,
                unitSuffix: "%",
                onCommit: onCommit
            )

            HapticSlider(
                title: "Grão",
                value: $recipe.grainAmount,
                range: 0.0...1.0,
                defaultValue: 0.0,
                unitSuffix: "%",
                onCommit: onCommit
            )

            // Texture Mode compact strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(TextureMode.allCases) { mode in
                        let selected = (recipe.textureMode == mode)
                        Button {
                            Haptics.selection()
                            recipe.textureMode = mode
                            recipe.grainSize = mode.recommendedGrainSize
                            onCommit()
                        } label: {
                            Text(mode.displayName)
                                .font(theme.typography.micro)
                                .foregroundStyle(selected ? palette.accent : palette.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule().fill(selected ? palette.accentSoft : palette.surfaceElevated)
                                )
                                .overlay(
                                    Capsule().strokeBorder(selected ? palette.accent.opacity(0.4) : palette.hairline, lineWidth: metrics.hairline)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
