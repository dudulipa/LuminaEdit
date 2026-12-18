import SwiftUI
import CoreImage
import LuminaEditShared

public enum StyleCustomizeSection: String, CaseIterable, Identifiable, Sendable {
    case palette
    case texture

    public var id: String { rawValue }

    public var uppercaseTitle: String {
        switch self {
        case .palette: return "PALETA"
        case .texture: return "TEXTURA"
        }
    }
}

/// Photographic Styles 3 (iPhone 18 Pro) workspace:
/// - State A (Default): Live thumbnail carousel (`Subtons | Padrão | Atmosferas`) with combined label badge
///   (`DRAMÁTICO + FILME`, `OURO + GRANULAÇÃO`), center dot, magnetic snap, edge fade, and `PERSONALIZAR`.
/// - State B (`PERSONALIZAR`): Top bar (`<`, `ESTILOS` / live readout, Reset), `PALETA | TEXTURA` glass segmented
///   control with stable height, 2D Dot Matrix Pad with proximity lens wave & monochrome X-axis lock,
///   and 5-button Texture + independent Grain tray with precision scrubbing rulers.
public struct StylesPad2DView: View {
    @Environment(ThemeManager.self) private var theme

    let sourceImage: CIImage?
    let sourceCacheKey: String
    @Binding var recipe: EditRecipe
    @Binding var isCustomizingPad: Bool
    @Binding var customizeSection: StyleCustomizeSection
    let onCommit: () -> Void

    @State private var styleThumbnails: [PhotographicStyleID: UIImage] = [:]
    @State private var centeredStyleID: PhotographicStyleID?
    @State private var isSynchronizingScroll = false

    // 2D Dot Matrix Pad states
    @State private var isDraggingPad = false
    @State private var hitOriginDetent = false

    // Palette scrubbing ruler states
    @State private var isScrubbingPalette = false
    @State private var paletteDragStartValue: Double?
    @State private var lastPaletteStep: Int?

    // Texture intensity scrubbing ruler states
    @State private var isScrubbingTexture = false
    @State private var textureDragStartValue: Double?
    @State private var lastTextureStep: Int?

    @Namespace private var customizeTabNS

    private let carouselStyles = PhotographicStyleID.carouselOrder
    private let thumbSize: CGFloat = 58
    private let padSize: CGFloat = 176

    public init(
        sourceImage: CIImage?,
        sourceCacheKey: String,
        recipe: Binding<EditRecipe>,
        isCustomizingPad: Binding<Bool>,
        customizeSection: Binding<StyleCustomizeSection>,
        onCommit: @escaping () -> Void
    ) {
        self.sourceImage = sourceImage
        self.sourceCacheKey = sourceCacheKey
        self._recipe = recipe
        self._isCustomizingPad = isCustomizingPad
        self._customizeSection = customizeSection
        self.onCommit = onCommit
        self._centeredStyleID = State(initialValue: recipe.wrappedValue.styleID)
    }

    private var styleProfile: PhotographicStyleProfile {
        recipe.styleID.profile
    }

    /// Vibrant accent swatch sampled from the active style's luminous upper-right palette vertex.
    private var styleHighlightColor: Color {
        if styleProfile.isMonochrome {
            return theme.palette.textPrimary
        }
        return styleProfile.padPalette[1].swiftUIColor
    }

    private var hasCustomizationToReset: Bool {
        let p = styleProfile
        return abs(recipe.styleTone - p.defaultTone) > 0.5
            || (!p.isMonochrome && abs(recipe.styleColor - p.defaultColor) > 0.5)
            || abs(recipe.stylePalette - p.defaultPaletteIntensity) > 0.5
            || recipe.textureMode != .standard
            || recipe.isGrainEnabled
    }

    private var customizeHeaderTitle: String {
        if isDraggingPad {
            let toneInt = Int(recipe.styleTone.rounded())
            if styleProfile.isMonochrome {
                return String(format: "TOM %+d", toneInt)
            }
            let colorInt = Int(recipe.styleColor.rounded())
            return String(format: "TOM %+d · COR %+d", toneInt, colorInt)
        }
        if isScrubbingPalette {
            return "PALETA \(Int(recipe.stylePalette.rounded()))"
        }
        if isScrubbingTexture {
            return "\(recipe.textureMode.uppercaseLabel) \(Int(recipe.textureIntensity.rounded()))"
        }
        return "ESTILOS"
    }

    public var body: some View {
        ZStack {
            if isCustomizingPad {
                customizeWorkspace
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.94).combined(with: .opacity),
                        removal: .scale(scale: 0.96).combined(with: .opacity)
                    ))
            } else {
                liveThumbnailCarouselWorkspace
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.96).combined(with: .opacity),
                        removal: .scale(scale: 0.94).combined(with: .opacity)
                    ))
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: isCustomizingPad)
        .onAppear {
            if centeredStyleID == nil {
                isSynchronizingScroll = true
                centeredStyleID = recipe.styleID
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    isSynchronizingScroll = false
                }
            }
        }
        .onChange(of: recipe.styleID) { _, newStyle in
            if centeredStyleID != newStyle {
                isSynchronizingScroll = true
                withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                    centeredStyleID = newStyle
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(120))
                    isSynchronizingScroll = false
                }
            }
        }
        .task(id: "\(sourceCacheKey)_\(sourceImage != nil)") {
            await loadLiveThumbnails()
        }
    }

    // MARK: - State A: Live Thumbnail Carousel

    private var liveThumbnailCarouselWorkspace: some View {
        let palette = theme.palette

        return VStack(spacing: 12) {
            // Floating combined style+texture/grain badge + 4x4pt center indicator dot
            VStack(spacing: 6) {
                Text(recipe.combinedStyleBadgeLabel)
                    .font(theme.typography.stylePill)
                    .tracking(1.1)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .luminaGlassCapsule(interactive: false)
                    .contentTransition(.numericText())

                Circle()
                    .fill(palette.textPrimary)
                    .frame(width: 4, height: 4)
            }

            // Magnetically centered horizontal thumbnail strip with edge fade mask
            GeometryReader { geo in
                let sideMargin = max((geo.size.width - thumbSize) * 0.5, 0)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(carouselStyles) { style in
                            carouselItem(for: style)
                                .id(style)
                        }
                    }
                    .scrollTargetLayout()
                    .frame(height: thumbSize + 10)
                }
                .contentMargins(.horizontal, sideMargin, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $centeredStyleID, anchor: .center)
                .onChange(of: centeredStyleID) { _, newStyle in
                    guard let newStyle, !isSynchronizingScroll else { return }
                    guard newStyle != recipe.styleID else { return }
                    Haptics.selection()
                    applySelectedStyle(newStyle)
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.12),
                            .init(color: .black, location: 0.88),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            }
            .frame(height: thumbSize + 12)

            // Centered Liquid Glass `PERSONALIZAR` capsule
            Button {
                Haptics.lightTap()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                    isCustomizingPad = true
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "circle.grid.3x3.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("PERSONALIZAR")
                        .font(theme.typography.stylePill)
                        .tracking(0.9)
                }
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, 16)
                .frame(height: 36)
                .contentShape(Capsule())
                .luminaGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Personalizar estilo fotográfico")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func carouselItem(for style: PhotographicStyleID) -> some View {
        let isSelected = (recipe.styleID == style)

        if style == .standard {
            // Symmetric vertical dividers flank Standard: Subtons (6) | Padrão (1) | Atmosferas (9)
            HStack(spacing: 10) {
                carouselDivider
                thumbnailButton(for: style, isSelected: isSelected)
                carouselDivider
            }
        } else {
            thumbnailButton(for: style, isSelected: isSelected)
        }
    }

    private var carouselDivider: some View {
        Capsule()
            .fill(theme.palette.textSecondary.opacity(0.34))
            .frame(width: 2, height: 36)
            .allowsHitTesting(false)
    }

    private func thumbnailButton(for style: PhotographicStyleID, isSelected: Bool) -> some View {
        let palette = theme.palette
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        return Button {
            if isSelected {
                Haptics.lightTap()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                    isCustomizingPad = true
                }
            } else {
                Haptics.selection()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                    centeredStyleID = style
                }
                applySelectedStyle(style)
            }
        } label: {
            ZStack {
                if let uiImage = styleThumbnails[style] {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(
                        colors: [
                            style.profile.padPalette[2].swiftUIColor,
                            style.profile.padPalette[1].swiftUIColor
                        ],
                        startPoint: .bottomLeading,
                        endPoint: .topTrailing
                    )
                }
            }
            .frame(width: thumbSize, height: thumbSize)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    isSelected ? palette.textPrimary : palette.hairlineStrong,
                    lineWidth: isSelected ? 2.0 : 0.75
                )
            )
            .scaleEffect(isSelected ? 1.06 : 0.96)
            .opacity(isSelected ? 1.0 : 0.78)
            .animation(.spring(response: 0.28, dampingFraction: 0.80), value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.profile.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - State B: PERSONALIZAR (`PALETA` | `TEXTURA`)

    private var customizeWorkspace: some View {
        let palette = theme.palette

        return VStack(spacing: 10) {
            // Top bar: `<` (Back), `ESTILOS` / live readout, Reset orb
            HStack(spacing: 8) {
                Button {
                    Haptics.lightTap()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        isCustomizingPad = false
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                        .luminaGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Voltar para o carrossel de estilos")

                Spacer(minLength: 4)

                VStack(spacing: 1) {
                    Text(customizeHeaderTitle)
                        .font(theme.typography.stylePill)
                        .monospacedDigit()
                        .tracking(1.1)
                        .foregroundStyle(palette.textPrimary)
                        .contentTransition(.numericText())

                    Text(recipe.combinedStyleBadgeLabel)
                        .font(.system(size: 9.5, weight: .medium))
                        .tracking(0.8)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    Haptics.detent()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                        recipe.resetStyleCustomization()
                    }
                    onCommit()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(hasCustomizationToReset ? palette.textPrimary : palette.textTertiary)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                        .luminaGlass(in: Circle(), interactive: hasCustomizationToReset)
                }
                .buttonStyle(.plain)
                .disabled(!hasCustomizationToReset)
                .accessibilityLabel("Redefinir personalização do estilo")
            }

            // Segmented Liquid Glass switcher: `PALETA` | `TEXTURA`
            HStack(spacing: 4) {
                ForEach(StyleCustomizeSection.allCases) { section in
                    let isSelected = (customizeSection == section)
                    Button {
                        guard customizeSection != section else { return }
                        Haptics.selection()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            customizeSection = section
                        }
                    } label: {
                        Text(section.uppercaseTitle)
                            .font(theme.typography.stylePill)
                            .tracking(0.9)
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(palette.glassSelectionFill)
                                        .matchedGeometryEffect(id: "styleCustomizeTab", in: customizeTabNS)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .luminaGlassCapsule(interactive: true)

            // Fixed-height content stage so toggling PALETA <-> TEXTURA never shifts layout height
            ZStack {
                if customizeSection == .palette {
                    paletteSectionContent
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    textureSectionContent
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
            }
            .frame(height: padSize + 48)
            .animation(.spring(response: 0.30, dampingFraction: 0.84), value: customizeSection)
        }
    }

    // MARK: - Sub-screen 1: PALETA (2D Dot Matrix Pad + Intensity Bar/Ruler)

    private var paletteSectionContent: some View {
        VStack(spacing: 12) {
            ZStack {
                dotMatrixPad2D
                    .opacity(isScrubbingPalette ? 0.0 : 1.0)
                    .scaleEffect(isScrubbingPalette ? 0.90 : 1.0)
                    .allowsHitTesting(!isScrubbingPalette)

                if isScrubbingPalette {
                    precisionRulerOverlay(
                        value: recipe.stylePalette,
                        caption: "PALETA",
                        accent: styleHighlightColor
                    )
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
                }
            }
            .frame(height: padSize)
            .animation(.spring(response: 0.30, dampingFraction: 0.82), value: isScrubbingPalette)

            intensityCompactBar(
                value: recipe.stylePalette,
                accent: styleHighlightColor,
                decreaseLabel: "Diminuir intensidade da paleta",
                increaseLabel: "Aumentar intensidade da paleta",
                onStep: { delta in
                    recipe.stylePalette = min(max((recipe.stylePalette + delta).rounded(), 0.0), 100.0)
                    onCommit()
                },
                onDragChanged: { translationX in
                    if !isScrubbingPalette {
                        isScrubbingPalette = true
                        paletteDragStartValue = recipe.stylePalette
                        lastPaletteStep = Int(recipe.stylePalette.rounded())
                        Haptics.lightTap()
                    }
                    let start = paletteDragStartValue ?? recipe.stylePalette
                    let next = min(max(start + (translationX / 2.1), 0.0), 100.0)
                    recipe.stylePalette = next
                    let step = Int(next.rounded())
                    if step != lastPaletteStep {
                        lastPaletteStep = step
                        Haptics.selection()
                    }
                },
                onDragEnded: {
                    isScrubbingPalette = false
                    paletteDragStartValue = nil
                    lastPaletteStep = nil
                    onCommit()
                }
            )
        }
    }

    private var dotMatrixPad2D: some View {
        let profile = styleProfile
        let meshColors = profile.meshPalette.map(\.swiftUIColor)
        let norm = StylePad2DMath.normalizedPoint(
            color: recipe.styleColor,
            tone: recipe.styleTone,
            isMonochrome: profile.isMonochrome
        )
        let defaultNorm = StylePad2DMath.normalizedPoint(
            color: profile.defaultColor,
            tone: profile.defaultTone,
            isMonochrome: profile.isMonochrome
        )

        let cx = Float(min(max(0.32 + norm.nx * 0.36, 0.22), 0.78))
        let cy = Float(min(max(0.32 + norm.ny * 0.36, 0.22), 0.78))

        let points: [SIMD2<Float>] = [
            [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
            [0.0, 0.5], [cx, cy],   [1.0, 0.5],
            [0.0, 1.0], [0.5, 1.0], [1.0, 1.0]
        ]

        let padShape = RoundedRectangle(cornerRadius: 30, style: .continuous)

        return GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let h = max(geo.size.height, 1)
            let inset: CGFloat = 15
            let gridW = max(w - inset * 2, 1)
            let gridH = max(h - inset * 2, 1)
            let puckX = inset + CGFloat(norm.nx) * gridW
            let puckY = inset + CGFloat(norm.ny) * gridH
            let defaultX = inset + CGFloat(defaultNorm.nx) * gridW
            let defaultY = inset + CGFloat(defaultNorm.ny) * gridH

            ZStack {
                MeshGradient(width: 3, height: 3, points: points, colors: meshColors)

                RadialGradient(
                    colors: [Color.clear, Color.black.opacity(0.24)],
                    center: .center,
                    startRadius: w * 0.25,
                    endRadius: w * 0.78
                )
                .allowsHitTesting(false)

                DotMatrixGridCanvas(
                    puckPosition: CGPoint(x: puckX, y: puckY),
                    defaultPosition: CGPoint(x: defaultX, y: defaultY),
                    inset: inset,
                    isMonochrome: profile.isMonochrome,
                    lensProgress: isDraggingPad ? 1.0 : 0.0
                )
                .allowsHitTesting(false)
                .animation(.spring(response: 0.32, dampingFraction: 0.78), value: isDraggingPad)

                // Active puck: 14pt crisp dot at rest -> 36pt luminous disc during drag
                let puckDiameter: CGFloat = isDraggingPad ? 36 : 14
                Circle()
                    .fill(Color.white.opacity(isDraggingPad ? 0.94 : 0.98))
                    .frame(width: puckDiameter, height: puckDiameter)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(isDraggingPad ? 0.65 : 0.0), lineWidth: 1.5)
                    )
                    .shadow(color: Color.black.opacity(isDraggingPad ? 0.34 : 0.42), radius: isDraggingPad ? 12 : 4, y: isDraggingPad ? 4 : 1.5)
                    .position(x: puckX, y: puckY)
                    .animation(.spring(response: 0.32, dampingFraction: 0.78), value: isDraggingPad)
                    .allowsHitTesting(false)
            }
            .clipShape(padShape)
            .overlay(
                padShape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.45), Color.white.opacity(0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
                .allowsHitTesting(false)
            )
            .shadow(color: Color.black.opacity(0.26), radius: 14, y: 6)
            .contentShape(padShape)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDraggingPad {
                            isDraggingPad = true
                            Haptics.lightTap()
                        }
                        let localX = Double(drag.location.x - inset)
                        let localY = Double(drag.location.y - inset)
                        let coords = StylePad2DMath.coordinates(
                            x: localX,
                            y: localY,
                            width: Double(gridW),
                            height: Double(gridH),
                            isMonochrome: profile.isMonochrome,
                            detentRadius: 8.0
                        )
                        if coords.snappedToCenter {
                            if !hitOriginDetent {
                                Haptics.detent()
                                hitOriginDetent = true
                            }
                        } else {
                            hitOriginDetent = false
                        }
                        recipe.styleColor = coords.color
                        recipe.styleTone = coords.tone
                    }
                    .onEnded { _ in
                        isDraggingPad = false
                        hitOriginDetent = false
                        onCommit()
                    }
            )
            .onTapGesture(count: 2) {
                Haptics.detent()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                    recipe.styleTone = profile.defaultTone
                    recipe.styleColor = profile.isMonochrome ? 0.0 : profile.defaultColor
                }
                onCommit()
            }
        }
        .frame(width: padSize, height: padSize)
        .accessibilityLabel("Pad 2D de Tom e Cor")
        .accessibilityValue("Tom \(Int(recipe.styleTone.rounded())), Cor \(Int(recipe.styleColor.rounded()))")
    }

    // MARK: - Sub-screen 2: TEXTURA (5 Circular Buttons + Independent Grain + Intensity Ruler)

    private var textureSectionContent: some View {
        let palette = theme.palette
        let showIntensityBar = (recipe.textureMode != .standard)

        return VStack(spacing: 12) {
            ZStack {
                VStack(spacing: 18) {
                    // 5 Circular 48pt buttons: PADRÃO, PELE SUAVE, BRILHO, FILME | GRANULAÇÃO
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(PhotoTextureMode.allCases) { mode in
                            let isSelected = (recipe.textureMode == mode)
                            textureCircularButton(
                                title: mode.uppercaseLabel,
                                iconName: mode.iconName,
                                isActive: isSelected
                            ) {
                                Haptics.selection()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    recipe.applyTextureMode(mode)
                                }
                                onCommit()
                            }
                            .frame(maxWidth: .infinity)
                        }

                        // Subtle vertical divider separating exclusive Texture modes from independent Grain toggle
                        Capsule()
                            .fill(palette.textSecondary.opacity(0.32))
                            .frame(width: 1.5, height: 34)
                            .padding(.top, 7)
                            .padding(.horizontal, 4)

                        // Independent GRANULAÇÃO toggle
                        textureCircularButton(
                            title: "GRANULAÇÃO",
                            iconName: "circle.hexagongrid",
                            isActive: recipe.isGrainEnabled
                        ) {
                            Haptics.selection()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                recipe.isGrainEnabled.toggle()
                            }
                            onCommit()
                        }
                        .frame(maxWidth: .infinity)
                    }

                    // Helpful concise hint explaining the selected texture/grain behavior
                    Text(textureDescription)
                        .font(theme.typography.caption)
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 12)
                }
                .opacity(isScrubbingTexture ? 0.0 : 1.0)
                .scaleEffect(isScrubbingTexture ? 0.94 : 1.0)
                .allowsHitTesting(!isScrubbingTexture)

                if isScrubbingTexture {
                    precisionRulerOverlay(
                        value: recipe.textureIntensity,
                        caption: recipe.textureMode.uppercaseLabel,
                        accent: palette.accent
                    )
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
                }
            }
            .frame(height: padSize)
            .animation(.spring(response: 0.30, dampingFraction: 0.82), value: isScrubbingTexture)

            // Bottom 36pt bar slot (identical height to PALETA's bar so switching never jumps)
            Group {
                if showIntensityBar {
                    intensityCompactBar(
                        value: recipe.textureIntensity,
                        accent: palette.accent,
                        decreaseLabel: "Diminuir intensidade da textura",
                        increaseLabel: "Aumentar intensidade da textura",
                        onStep: { delta in
                            recipe.textureIntensity = min(max((recipe.textureIntensity + delta).rounded(), 0.0), 100.0)
                            onCommit()
                        },
                        onDragChanged: { translationX in
                            if !isScrubbingTexture {
                                isScrubbingTexture = true
                                textureDragStartValue = recipe.textureIntensity
                                lastTextureStep = Int(recipe.textureIntensity.rounded())
                                Haptics.lightTap()
                            }
                            let start = textureDragStartValue ?? recipe.textureIntensity
                            let next = min(max(start + (translationX / 2.1), 0.0), 100.0)
                            recipe.textureIntensity = next
                            let step = Int(next.rounded())
                            if step != lastTextureStep {
                                lastTextureStep = step
                                Haptics.selection()
                            }
                        },
                        onDragEnded: {
                            isScrubbingTexture = false
                            textureDragStartValue = nil
                            lastTextureStep = nil
                            onCommit()
                        }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                } else {
                    Color.clear
                        .frame(height: 36)
                }
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.84), value: showIntensityBar)
        }
    }

    private func textureCircularButton(
        title: String,
        iconName: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let palette = theme.palette

        return Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    if isActive {
                        Circle()
                            .fill(Color.white)
                            .shadow(color: Color.black.opacity(0.22), radius: 6, y: 2)
                    }

                    Image(systemName: iconName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isActive ? Color(white: 0.08) : palette.textPrimary)
                }
                .frame(width: 48, height: 48)
                .contentShape(Circle())
                .modifier(InactiveGlassCircleModifier(isActive: isActive))

                Text(title)
                    .font(.system(size: 8.5, weight: isActive ? .bold : .semibold))
                    .tracking(0.3)
                    .foregroundStyle(isActive ? palette.textPrimary : palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var textureDescription: String {
        switch recipe.textureMode {
        case .standard:
            return recipe.isGrainEnabled
                ? "Granulação analógica ativa sobre a foto original."
                : "Escolha uma textura óptica ou ative a granulação independente."
        case .softSkin:
            return "Suavização seletiva de pele preservando cílios, sobrancelhas e detalhes."
        case .glow:
            return "Difusão óptica suave nas altas luzes estilo Black Pro-Mist."
        case .film:
            return "Halation quente e rolloff de filme negativo com granulação opcional."
        }
    }

    // MARK: - Shared Compact Intensity Bar (`− |||||||| +`) & Precision Ruler Overlay

    private func intensityCompactBar(
        value: Double,
        accent: Color,
        decreaseLabel: String,
        increaseLabel: String,
        onStep: @escaping (Double) -> Void,
        onDragChanged: @escaping (Double) -> Void,
        onDragEnded: @escaping () -> Void
    ) -> some View {
        let palette = theme.palette
        let barCount = 14
        let activeBars = Int(((value / 100.0) * Double(barCount)).rounded())

        return HStack(spacing: 12) {
            Button {
                Haptics.lightTap()
                onStep(-5.0)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(decreaseLabel)

            HStack(spacing: 4) {
                ForEach(0..<barCount, id: \.self) { index in
                    let isFilled = index < activeBars
                    Capsule()
                        .fill(isFilled ? accent : palette.textSecondary.opacity(0.26))
                        .frame(width: 2.5, height: isFilled ? 14 : 11)
                        .animation(.easeOut(duration: 0.12), value: activeBars)
                }
            }
            .padding(.horizontal, 4)

            Button {
                Haptics.lightTap()
                onStep(5.0)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(increaseLabel)
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .contentShape(Capsule())
        .luminaGlassCapsule(interactive: true)
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { drag in
                    onDragChanged(Double(drag.translation.width))
                }
                .onEnded { _ in
                    onDragEnded()
                }
        )
    }

    private func precisionRulerOverlay(value: Double, caption: String, accent: Color) -> some View {
        let palette = theme.palette
        let normalized = min(max(value / 100.0, 0.0), 1.0)
        let intVal = Int(value.rounded())

        return VStack(spacing: 16) {
            VStack(spacing: 2) {
                Text("\(intVal)")
                    .font(theme.typography.rulerReadout)
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
                    .contentTransition(.numericText())

                Text(caption)
                    .font(theme.typography.telemetrySmall)
                    .tracking(1.4)
                    .foregroundStyle(palette.textSecondary)
            }

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let tickCount = 41
                let spacing: CGFloat = 7.5
                let totalSpan = CGFloat(tickCount - 1) * spacing
                let shift = (0.5 - CGFloat(normalized)) * totalSpan

                ZStack {
                    Canvas { context, size in
                        let centerX = size.width * 0.5
                        let baselineY = size.height * 0.55

                        for i in 0..<tickCount {
                            let x = centerX + (CGFloat(i) - CGFloat(tickCount - 1) * 0.5) * spacing + shift
                            guard x >= -4, x <= size.width + 4 else { continue }
                            let isMajor = (i % 5 == 0)
                            let tickHeight: CGFloat = isMajor ? 22 : 13
                            let rect = CGRect(
                                x: x - 0.85,
                                y: baselineY - tickHeight * 0.5,
                                width: 1.7,
                                height: tickHeight
                            )
                            let distanceRatio = abs(x - centerX) / max(size.width * 0.5, 1)
                            let edgeAlpha = max(0.0, 1.0 - Double(distanceRatio) * 1.15)
                            let active = CGFloat(i) / CGFloat(tickCount - 1) <= CGFloat(normalized) + 0.01
                            let color = active
                                ? accent.opacity(edgeAlpha * (isMajor ? 0.95 : 0.72))
                                : palette.textSecondary.opacity(edgeAlpha * (isMajor ? 0.55 : 0.30))
                            context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
                        }
                    }

                    Capsule()
                        .fill(palette.textPrimary)
                        .frame(width: 2.5, height: 34)
                        .position(x: width * 0.5, y: geo.size.height * 0.52)
                }
            }
            .frame(height: 44)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Helpers

    private func applySelectedStyle(_ style: PhotographicStyleID) {
        recipe.applyStyle(style)
        onCommit()
    }

    private func loadLiveThumbnails() async {
        guard let ci = sourceImage else { return }
        let rendered = await ImagePipeline.shared.renderStyleThumbnailsAsync(
            source: ci,
            baseRecipe: recipe,
            styles: carouselStyles,
            thumbnailDimension: 140,
            sourceKey: sourceCacheKey
        )
        styleThumbnails = rendered
    }
}

private struct InactiveGlassCircleModifier: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        if isActive {
            content
        } else {
            content.luminaGlass(in: Circle(), interactive: true)
        }
    }
}

/// Animatable 11×11 Dot Matrix Canvas driving the Gaussian/cosine proximity lens wave at 60/120fps.
private struct DotMatrixGridCanvas: View, @MainActor Animatable {
    let puckPosition: CGPoint
    let defaultPosition: CGPoint
    let inset: CGFloat
    let isMonochrome: Bool
    var lensProgress: Double

    var animatableData: Double {
        get { lensProgress }
        set { lensProgress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let gridCount = 11
            let usableW = max(size.width - inset * 2, 1)
            let usableH = max(size.height - inset * 2, 1)
            let stepX = usableW / CGFloat(gridCount - 1)
            let stepY = usableH / CGFloat(gridCount - 1)

            let centerCol = gridCount / 2
            let activeCol = isMonochrome ? centerCol : Int(((puckPosition.x - inset) / max(stepX, 1)).rounded())
            let activeRow = Int(((puckPosition.y - inset) / max(stepY, 1)).rounded())

            let lensRadius = Double(min(size.width, size.height) * 0.34)

            for row in 0..<gridCount {
                for col in 0..<gridCount {
                    let x = inset + CGFloat(col) * stepX
                    let y = inset + CGFloat(row) * stepY
                    let dx = Double(x - puckPosition.x)
                    let dy = Double(y - puckPosition.y)
                    let dist = hypot(dx, dy)

                    let isOnAxis = isMonochrome ? (col == centerCol) : (row == activeRow || col == activeCol)
                    let influence = StylePad2DMath.lensInfluence(distance: dist, radius: lensRadius) * lensProgress

                    let baseRadius: CGFloat = isOnAxis ? 1.85 : 1.40
                    let radius = baseRadius + CGFloat(influence) * 2.85

                    let baseAlpha = isOnAxis ? 0.58 : (isMonochrome ? 0.18 : 0.28)
                    let alpha = min(0.92, baseAlpha + influence * 0.52)

                    let dotRect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: dotRect), with: .color(Color.white.opacity(alpha)))
                }
            }

            // Subtle hollow ring marking the style's neutral/default point
            let ringRadius: CGFloat = 4.2
            let ringRect = CGRect(
                x: defaultPosition.x - ringRadius,
                y: defaultPosition.y - ringRadius,
                width: ringRadius * 2,
                height: ringRadius * 2
            )
            context.stroke(
                Path(ellipseIn: ringRect),
                with: .color(Color.white.opacity(0.68)),
                lineWidth: 1.25
            )
        }
    }
}
