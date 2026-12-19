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

/// Photographic Styles 3 (iPhone 18 Pro / iOS 27) bottom workspace:
/// - State A (Carrossel): Combined title (`DOURADO + PELE SUAVE`), `4×4pt` center dot, 16 live thumbnails
///   with two vertical capsule dividers (`6 SUBTONS | PADRÃO | 9 AMBIENTE`), edge fade, magnetic snap, and `PERSONALIZAR`.
/// - State B (`PERSONALIZAR`): Fixed-height `PALETA | TEXTURA` workspace with 1:1 `11×11` Dot Matrix Pad
///   (live `TOM / COR / PALETA` readout replacing segmented pill during drag + `36pt` disc & Gaussian lens ripple),
///   palette compact bar `− |||||||| +` + scrubbing ruler, and 5-button `TEXTURA` tray with aligned mini intensity
///   ticks under the active button & full-width sliding horizontal ruler.
public struct StylesPad2DView: View {
    @Environment(ThemeManager.self) private var theme

    let sourceImage: CIImage?
    let sourceCacheKey: String
    @Binding var recipe: EditRecipe
    @Binding var isCustomizingPad: Bool
    @Binding var customizeSection: StyleCustomizeSection
    let onCommit: () -> Void

    /// Optional deterministic preview state flags used exclusively by `-useMockData` CI screenshot scenarios.
    private let initialForcePadDragging: Bool
    private let initialForceTextureRuler: Bool

    @State private var styleThumbnails: [PhotographicStyleID: UIImage] = [:]
    @State private var centeredStyleID: PhotographicStyleID?
    @State private var isSynchronizingScroll = false

    // 2D Dot Matrix Pad drag states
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

    public init(
        sourceImage: CIImage?,
        sourceCacheKey: String,
        recipe: Binding<EditRecipe>,
        isCustomizingPad: Binding<Bool>,
        customizeSection: Binding<StyleCustomizeSection>,
        initialForcePadDragging: Bool = false,
        initialForceTextureRuler: Bool = false,
        onCommit: @escaping () -> Void
    ) {
        self.sourceImage = sourceImage
        self.sourceCacheKey = sourceCacheKey
        self._recipe = recipe
        self._isCustomizingPad = isCustomizingPad
        self._customizeSection = customizeSection
        self.initialForcePadDragging = initialForcePadDragging
        self.initialForceTextureRuler = initialForceTextureRuler
        self.onCommit = onCommit
        self._centeredStyleID = State(initialValue: recipe.wrappedValue.styleID)
        self._isDraggingPad = State(initialValue: initialForcePadDragging)
        self._isScrubbingTexture = State(initialValue: initialForceTextureRuler)
    }

    private var styleProfile: PhotographicStyleProfile {
        recipe.styleID.profile
    }

    /// Everything the carousel thumbnails depend on except the style itself (crop, rotation, light, color...).
    /// Each thumbnail replaces style, texture and grain, so changing those must not re-render the carousel.
    private var thumbnailBaseKey: String {
        var base = recipe
        base.applyStyle(.standard)
        base.textureMode = .standard
        base.textureIntensity = 0
        base.isGrainEnabled = false
        return "\(sourceCacheKey)_\(base.hashValue)"
    }

    public var body: some View {
        ZStack {
            if isCustomizingPad {
                customizeWorkspace
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                liveThumbnailCarouselWorkspace
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: isCustomizingPad)
        .task(id: "\(thumbnailBaseKey)_\(sourceImage != nil)") {
            await loadLiveThumbnails()
        }
    }

    // MARK: - State A: Live Thumbnail Carousel (iOS 27 Exact Layout)

    private var liveThumbnailCarouselWorkspace: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(spacing: 0) {
            // Combined uppercase title (`DOURADO + PELE SUAVE`, `PADRÃO`, `DRAMÁTICO + FILME`) + 4×4pt center dot
            VStack(spacing: 6) {
                Text(recipe.combinedDisplayTitle)
                    .font(theme.typography.styleCombinedTitle)
                    .tracking(0.9)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .contentTransition(.numericText())

                Circle()
                    .fill(palette.textPrimary)
                    .frame(width: metrics.styleDotSize, height: metrics.styleDotSize)
            }
            .padding(.bottom, 10)

            // Magnetically centered horizontal thumbnail strip with edge fade mask
            GeometryReader { geo in
                let sideMargin = max((geo.size.width - metrics.styleThumbWidth) * 0.5, 0)

                ScrollViewReader { scrollProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(carouselStyles) { style in
                                carouselItem(for: style)
                                    .id(style)
                            }
                        }
                        .scrollTargetLayout()
                        .frame(height: metrics.styleThumbHeight + 8)
                    }
                    .contentMargins(.horizontal, sideMargin, for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $centeredStyleID, anchor: .center)
                    .onAppear {
                        isSynchronizingScroll = true
                        centeredStyleID = recipe.styleID
                        scrollProxy.scrollTo(recipe.styleID, anchor: .center)
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(80))
                            scrollProxy.scrollTo(recipe.styleID, anchor: .center)
                            try? await Task.sleep(for: .milliseconds(80))
                            isSynchronizingScroll = false
                        }
                    }
                    .onChange(of: recipe.styleID) { _, newStyle in
                        if centeredStyleID != newStyle {
                            isSynchronizingScroll = true
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                                centeredStyleID = newStyle
                                scrollProxy.scrollTo(newStyle, anchor: .center)
                            }
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(150))
                                isSynchronizingScroll = false
                            }
                        }
                    }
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
                                .init(color: .black, location: 0.10),
                                .init(color: .black, location: 0.90),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                }
            }
            .frame(height: metrics.styleThumbHeight + 10)
            .padding(.bottom, 14)

            // Centered `PERSONALIZAR` capsule
            Button {
                Haptics.lightTap()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
                    isCustomizingPad = true
                }
            } label: {
                Text("PERSONALIZAR")
                    .font(theme.typography.stylePill)
                    .tracking(0.8)
                    .foregroundStyle(palette.mode == .light ? palette.textOnPhoto : palette.textPrimary)
                    .padding(.horizontal, 18)
                    .frame(height: 30)
                    .background(Capsule().fill(palette.personalizePillFill))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Personalizar estilo fotográfico")
        }
    }

    @ViewBuilder
    private func carouselItem(for style: PhotographicStyleID) -> some View {
        let isSelected = (recipe.styleID == style)

        if style == .standard {
            // Symmetric vertical capsule dividers flanking PADRÃO: 6 SUBTONS | PADRÃO | 9 AMBIENTE
            HStack(spacing: 12) {
                carouselDivider
                thumbnailButton(for: style, isSelected: isSelected)
                carouselDivider
            }
        } else {
            thumbnailButton(for: style, isSelected: isSelected)
        }
    }

    private var carouselDivider: some View {
        let metrics = theme.metrics
        return Capsule()
            .fill(theme.palette.textSecondary.opacity(0.30))
            .frame(width: metrics.styleDividerWidth, height: metrics.styleDividerHeight)
            .allowsHitTesting(false)
    }

    private func thumbnailButton(for style: PhotographicStyleID, isSelected: Bool) -> some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let shape = RoundedRectangle(cornerRadius: metrics.styleThumbRadius, style: .continuous)

        return Button {
            if isSelected {
                Haptics.lightTap()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
                    isCustomizingPad = true
                }
            } else {
                Haptics.selection()
                withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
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
            .frame(width: metrics.styleThumbWidth, height: metrics.styleThumbHeight)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    isSelected ? palette.textPrimary.opacity(0.35) : palette.hairline,
                    lineWidth: isSelected ? 1.0 : metrics.hairline
                )
            )
            .scaleEffect(isSelected ? 1.03 : 0.96)
            .opacity(isSelected ? 1.0 : 0.82)
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.profile.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - State B: PERSONALIZAR (`PALETA` | `TEXTURA`)

    private var customizeWorkspace: some View {
        let metrics = theme.metrics
        let showLivePadReadout = (customizeSection == .palette && isDraggingPad)

        return VStack(spacing: 14) {
            // Top 34pt slot: `PALETA | TEXTURA` segmented glass capsule <-> live `TOM  COR  PALETA` readout during Pad drag
            ZStack {
                paletteTextureSegmentedControl
                    .opacity(showLivePadReadout ? 0.0 : 1.0)
                    .scaleEffect(showLivePadReadout ? 0.96 : 1.0)
                    .allowsHitTesting(!showLivePadReadout)

                if showLivePadReadout {
                    livePadNumericReadoutBar
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .frame(height: 34)
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: showLivePadReadout)

            // Fixed-height content stage so toggling PALETA <-> TEXTURA or opening a ruler NEVER shifts the photo
            ZStack {
                if customizeSection == .palette {
                    paletteSectionContent
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else {
                    textureSectionContent
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .frame(height: metrics.padSize + 44)
            .animation(.spring(response: 0.30, dampingFraction: 0.84), value: customizeSection)
        }
    }

    private var paletteTextureSegmentedControl: some View {
        let palette = theme.palette

        return HStack(spacing: 2) {
            ForEach(StyleCustomizeSection.allCases) { section in
                let isSelected = (customizeSection == section)
                Button {
                    guard customizeSection != section else { return }
                    Haptics.selection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        isScrubbingPalette = false
                        isScrubbingTexture = false
                        customizeSection = section
                    }
                } label: {
                    Text(section.uppercaseTitle)
                        .font(theme.typography.stylePill)
                        .tracking(0.8)
                        .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                        .frame(width: 92, height: 28)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(palette.segmentedSelectedFill)
                                    .shadow(color: palette.shadowSoft.opacity(0.35), radius: 3, y: 1)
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
    }

    /// Exact iOS 27 live numeric readout displayed in the `PALETA | TEXTURA` slot during 2D Pad drag:
    /// `TOM 27   |   COR 14   |   PALETA 85`
    private var livePadNumericReadoutBar: some View {
        let palette = theme.palette
        let toneInt = Int(recipe.styleTone.rounded())
        let colorInt = styleProfile.isMonochrome ? 0 : Int(recipe.styleColor.rounded())
        let paletteInt = Int(recipe.stylePalette.rounded())

        return HStack(spacing: 14) {
            readoutUnit(label: "TOM", value: "\(toneInt)")
            readoutHairline(color: palette.hairlineStrong)
            readoutUnit(label: "COR", value: "\(colorInt)")
            readoutHairline(color: palette.hairlineStrong)
            readoutUnit(label: "PALETA", value: "\(paletteInt)")
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tom \(toneInt), Cor \(colorInt), Paleta \(paletteInt)")
    }

    private func readoutUnit(label: String, value: String) -> some View {
        let palette = theme.palette
        return HStack(spacing: 5) {
            Text(label)
                .font(theme.typography.liveReadoutLabel)
                .tracking(0.6)
                .foregroundStyle(palette.textSecondary)
            Text(value)
                .font(theme.typography.liveReadoutValue)
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
                .contentTransition(.numericText())
        }
    }

    private func readoutHairline(color: Color) -> some View {
        Capsule()
            .fill(color)
            .frame(width: 1, height: 11)
    }

    // MARK: - Sub-tab 1: PALETA (1:1 Dot Matrix Pad + `− |||||||| +` Bar & Scrubbing Ruler)

    private var paletteSectionContent: some View {
        let metrics = theme.metrics

        return VStack(spacing: 14) {
            ZStack {
                dotMatrixPad2D
                    .opacity(isScrubbingPalette ? 0.0 : 1.0)
                    .scaleEffect(isScrubbingPalette ? 0.92 : 1.0)
                    .allowsHitTesting(!isScrubbingPalette)

                if isScrubbingPalette {
                    slidingPrecisionRuler(
                        value: recipe.stylePalette,
                        onDragChanged: handlePaletteDragChanged,
                        onDragEnded: handlePaletteDragEnded
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
            .frame(height: metrics.padSize)
            .animation(.spring(response: 0.30, dampingFraction: 0.82), value: isScrubbingPalette)

            // Compact `− |||||||| +` palette intensity bar (fades out cleanly while dragging the 2D Pad)
            paletteCompactBar
                .frame(height: 30)
                .opacity((isDraggingPad || isScrubbingPalette) ? 0.0 : 1.0)
                .allowsHitTesting(!isDraggingPad && !isScrubbingPalette)
                .animation(.easeInOut(duration: 0.18), value: isDraggingPad)
                .animation(.easeInOut(duration: 0.18), value: isScrubbingPalette)
        }
    }

    private var dotMatrixPad2D: some View {
        let palette = theme.palette
        let metrics = theme.metrics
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

        let padShape = RoundedRectangle(cornerRadius: metrics.padRadius, style: .continuous)

        return GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let h = max(geo.size.height, 1)
            let inset: CGFloat = 16
            let gridW = max(w - inset * 2, 1)
            let gridH = max(h - inset * 2, 1)
            let puckX = inset + CGFloat(norm.nx) * gridW
            let puckY = inset + CGFloat(norm.ny) * gridH
            let defaultX = inset + CGFloat(defaultNorm.nx) * gridW
            let defaultY = inset + CGFloat(defaultNorm.ny) * gridH

            ZStack {
                MeshGradient(width: 3, height: 3, points: points, colors: meshColors)

                RadialGradient(
                    colors: [Color.clear, palette.padVignette],
                    center: .center,
                    startRadius: w * 0.24,
                    endRadius: w * 0.78
                )
                .allowsHitTesting(false)

                DotMatrixGridCanvas(
                    puckPosition: CGPoint(x: puckX, y: puckY),
                    defaultPosition: CGPoint(x: defaultX, y: defaultY),
                    inset: inset,
                    isMonochrome: profile.isMonochrome,
                    dotColor: palette.padDotBase,
                    ringColor: palette.padDefaultRing,
                    lensProgress: isDraggingPad ? 1.0 : 0.0
                )
                .allowsHitTesting(false)
                .animation(.spring(response: 0.32, dampingFraction: 0.80), value: isDraggingPad)

                // Active puck: crisp 10pt dot at rest -> 36pt luminous glowing disc during drag
                let puckDiameter: CGFloat = isDraggingPad ? metrics.padPuckDragging : metrics.padPuckIdle
                Circle()
                    .fill(palette.padPuckFill.opacity(isDraggingPad ? 0.96 : 0.98))
                    .frame(width: puckDiameter, height: puckDiameter)
                    .overlay(
                        Circle()
                            .strokeBorder(palette.padPuckStroke, lineWidth: isDraggingPad ? 1.5 : 0.0)
                    )
                    .shadow(
                        color: palette.padShadow,
                        radius: isDraggingPad ? 14 : 3,
                        y: isDraggingPad ? 3 : 1
                    )
                    .position(x: puckX, y: puckY)
                    .animation(.spring(response: 0.32, dampingFraction: 0.80), value: isDraggingPad)
                    .allowsHitTesting(false)
            }
            .clipShape(padShape)
            .overlay(
                padShape.strokeBorder(
                    LinearGradient(
                        colors: [palette.padBorderTop, palette.padBorderBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
                .allowsHitTesting(false)
            )
            .shadow(color: palette.padShadow, radius: 12, y: 5)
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
                            detentRadius: 3.5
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
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
                            isDraggingPad = false
                        }
                        hitOriginDetent = false
                        onCommit()
                    }
            )
            .onTapGesture(count: 2) {
                Haptics.detent()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
                    recipe.styleTone = profile.defaultTone
                    recipe.styleColor = profile.isMonochrome ? 0.0 : profile.defaultColor
                }
                onCommit()
            }
        }
        .frame(width: metrics.padSize, height: metrics.padSize)
        .accessibilityLabel("Pad 2D de Tom e Cor")
        .accessibilityValue("Tom \(Int(recipe.styleTone.rounded())), Cor \(Int(recipe.styleColor.rounded()))")
    }

    /// Minimalist iOS 27 `−  ||||||||..  +` palette bar directly below the 2D Pad.
    private var paletteCompactBar: some View {
        let palette = theme.palette
        let barCount = 10
        let activeBars = Int(((recipe.stylePalette / 100.0) * Double(barCount)).rounded())

        return HStack(spacing: 12) {
            Button {
                Haptics.lightTap()
                recipe.stylePalette = min(max((recipe.stylePalette - 5.0).rounded(), 0.0), 100.0)
                onCommit()
            } label: {
                Image(systemName: "minus")
                    .font(theme.typography.iconSmall)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Diminuir intensidade da paleta")

            HStack(spacing: 5) {
                ForEach(0..<barCount, id: \.self) { index in
                    let isFilled = index < activeBars
                    Capsule()
                        .fill(isFilled ? palette.rulerTickActive : palette.rulerTickInactive)
                        .frame(width: 2.2, height: 11)
                        .animation(.easeOut(duration: 0.12), value: activeBars)
                }
            }
            .padding(.horizontal, 4)

            Button {
                Haptics.lightTap()
                recipe.stylePalette = min(max((recipe.stylePalette + 5.0).rounded(), 0.0), 100.0)
                onCommit()
            } label: {
                Image(systemName: "plus")
                    .font(theme.typography.iconSmall)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Aumentar intensidade da paleta")
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { drag in
                    handlePaletteDragChanged(Double(drag.translation.width))
                }
                .onEnded { _ in
                    handlePaletteDragEnded()
                }
        )
    }

    private func handlePaletteDragChanged(_ translationX: Double) {
        if !isScrubbingPalette {
            isScrubbingPalette = true
            paletteDragStartValue = recipe.stylePalette
            lastPaletteStep = Int(recipe.stylePalette.rounded())
            Haptics.lightTap()
        }
        let start = paletteDragStartValue ?? recipe.stylePalette
        let next = min(max(start + (translationX / 2.2), 0.0), 100.0)
        recipe.stylePalette = next
        let step = Int(next.rounded())
        if step != lastPaletteStep {
            lastPaletteStep = step
            Haptics.selection()
        }
    }

    private func handlePaletteDragEnded() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
            isScrubbingPalette = false
        }
        paletteDragStartValue = nil
        lastPaletteStep = nil
        onCommit()
    }

    // MARK: - Sub-tab 2: TEXTURA (5 Circular Buttons + Aligned Mini Intensity Bar + Sliding Ruler)

    private var textureSectionContent: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return ZStack {
            // 5 Circular 48pt buttons + thin vertical divider + aligned mini intensity ticks under active mode
            VStack(spacing: 0) {
                Spacer(minLength: 14)

                HStack(alignment: .top, spacing: 0) {
                    ForEach(PhotoTextureMode.allCases) { mode in
                        let isSelected = (recipe.textureMode == mode)
                        textureModeColumn(mode: mode, isSelected: isSelected)
                            .frame(maxWidth: .infinity)
                    }

                    // Thin vertical divider (`1pt × 38pt`) separating exclusive Texture modes from independent GRANULAR
                    Capsule()
                        .fill(palette.hairlineStrong)
                        .frame(width: metrics.textureDividerWidth, height: metrics.textureDividerHeight)
                        .padding(.top, 5)
                        .padding(.horizontal, 4)

                    // Independent GRANULAR toggle (can stay active simultaneously with FILME or any texture)
                    grainToggleColumn
                        .frame(maxWidth: .infinity)
                }

                Spacer(minLength: 20)
            }
            .opacity(isScrubbingTexture ? 0.0 : 1.0)
            .scaleEffect(isScrubbingTexture ? 0.94 : 1.0)
            .allowsHitTesting(!isScrubbingTexture)
            // Horizontal scrub gesture anywhere over the texture tray when a non-standard texture is active
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { drag in
                        guard recipe.textureMode != .standard else { return }
                        guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                        handleTextureDragChanged(Double(drag.translation.width))
                    }
                    .onEnded { _ in
                        if isScrubbingTexture {
                            handleTextureDragEnded()
                        }
                    }
            )

            // Full-width sliding horizontal ruler + large centered tabular number (`0`–`100`)
            if isScrubbingTexture {
                slidingPrecisionRuler(
                    value: recipe.textureIntensity,
                    onDragChanged: handleTextureDragChanged,
                    onDragEnded: handleTextureDragEnded
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.80), value: isScrubbingTexture)
    }

    private func textureModeColumn(mode: PhotoTextureMode, isSelected: Bool) -> some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let showMiniTicks = isSelected && (mode != .standard)

        return VStack(spacing: 8) {
            Button {
                Haptics.selection()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    recipe.applyTextureMode(mode)
                }
                onCommit()
            } label: {
                VStack(spacing: 8) {
                    textureCircleGlyph(mode: mode, isActive: isSelected)
                        .frame(width: metrics.textureOrbSize, height: metrics.textureOrbSize)

                    Text(mode.buttonLabel)
                        .font(isSelected ? theme.typography.textureButtonLabelActive : theme.typography.textureButtonLabel)
                        .tracking(0.3)
                        .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .frame(height: 24, alignment: .top)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(mode.displayName)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            // Mini vertical tick-bar aligned directly underneath the active texture button (hidden on PADRÃO)
            miniAlignedIntensityBar(value: recipe.textureIntensity)
                .frame(height: 18)
                .opacity(showMiniTicks ? 1.0 : 0.0)
                .allowsHitTesting(showMiniTicks)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard showMiniTicks else { return }
                    Haptics.lightTap()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                        isScrubbingTexture = true
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { drag in
                            guard showMiniTicks else { return }
                            handleTextureDragChanged(Double(drag.translation.width))
                        }
                        .onEnded { _ in
                            if isScrubbingTexture {
                                handleTextureDragEnded()
                            }
                        }
                )
        }
    }

    private var grainToggleColumn: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let isActive = recipe.isGrainEnabled

        return VStack(spacing: 8) {
            Button {
                Haptics.selection()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    recipe.isGrainEnabled.toggle()
                }
                onCommit()
            } label: {
                VStack(spacing: 8) {
                    ZStack {
                        textureOrbBackground(isActive: isActive)
                        GrainMatrixGlyph(color: isActive ? palette.activeOrbIcon : palette.textSecondary)
                            .frame(width: 22, height: 22)
                    }
                    .frame(width: metrics.textureOrbSize, height: metrics.textureOrbSize)

                    Text("GRANULAR")
                        .font(isActive ? theme.typography.textureButtonLabelActive : theme.typography.textureButtonLabel)
                        .tracking(0.3)
                        .foregroundStyle(isActive ? palette.textPrimary : palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .frame(height: 24, alignment: .top)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Granular")
            .accessibilityAddTraits(isActive ? .isSelected : [])

            Color.clear.frame(height: 18)
        }
    }

    @ViewBuilder
    private func textureCircleGlyph(mode: PhotoTextureMode, isActive: Bool) -> some View {
        let palette = theme.palette
        let iconColor = isActive ? palette.activeOrbIcon : palette.textSecondary

        ZStack {
            textureOrbBackground(isActive: isActive)

            switch mode {
            case .standard:
                Image(systemName: "circle.slash")
                    .font(theme.typography.iconTexture)
                    .foregroundStyle(iconColor)
            case .softSkin:
                Image(systemName: "person.fill")
                    .font(theme.typography.iconTexture)
                    .foregroundStyle(iconColor)
            case .glow:
                GlowHaloGlyph(color: iconColor)
                    .frame(width: 22, height: 22)
            case .film:
                Image(systemName: "film")
                    .font(theme.typography.iconTexture)
                    .foregroundStyle(iconColor)
            }
        }
    }

    @ViewBuilder
    private func textureOrbBackground(isActive: Bool) -> some View {
        let palette = theme.palette
        if isActive {
            Circle()
                .fill(palette.activeOrbSurface)
                .shadow(color: palette.shadowSoft, radius: 6, y: 2)
        } else {
            Circle()
                .fill(palette.inactiveOrbSurface)
                .luminaGlass(in: Circle(), interactive: true)
        }
    }

    /// 9-tick mini intensity bar positioned directly below the selected texture button (`PELE SUAVE`, `BRILHO`, or `FILME`).
    private func miniAlignedIntensityBar(value: Double) -> some View {
        let palette = theme.palette
        let totalTicks = 9
        let activeTicks = max(1, Int(((value / 100.0) * Double(totalTicks)).rounded()))

        return HStack(spacing: 2.6) {
            ForEach(0..<totalTicks, id: \.self) { idx in
                let isFilled = idx < activeTicks
                Capsule()
                    .fill(isFilled ? palette.rulerTickActive : palette.rulerTickInactive)
                    .frame(width: 1.8, height: isFilled ? 9 : 7)
            }
        }
    }

    private func handleTextureDragChanged(_ translationX: Double) {
        if !isScrubbingTexture {
            isScrubbingTexture = true
            textureDragStartValue = recipe.textureIntensity
            lastTextureStep = Int(recipe.textureIntensity.rounded())
            Haptics.lightTap()
        }
        let start = textureDragStartValue ?? recipe.textureIntensity
        let next = min(max(start + (translationX / 2.2), 0.0), 100.0)
        recipe.textureIntensity = next
        let step = Int(next.rounded())
        if step != lastTextureStep {
            lastTextureStep = step
            Haptics.selection()
        }
    }

    private func handleTextureDragEnded() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
            isScrubbingTexture = false
        }
        textureDragStartValue = nil
        lastTextureStep = nil
        onCommit()
    }

    // MARK: - Full-Width Sliding Precision Horizontal Ruler (Matches Video 00:23–00:25)

    private func slidingPrecisionRuler(
        value: Double,
        onDragChanged: @escaping (Double) -> Void,
        onDragEnded: @escaping () -> Void
    ) -> some View {
        let palette = theme.palette
        let normalized = min(max(value / 100.0, 0.0), 1.0)
        let intVal = Int(value.rounded())

        return VStack(spacing: 22) {
            Text("\(intVal)")
                .font(theme.typography.rulerReadout)
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
                .contentTransition(.numericText())

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let tickCount = 51
                let spacing: CGFloat = 7.2
                let totalSpan = CGFloat(tickCount - 1) * spacing
                let shift = (0.5 - CGFloat(normalized)) * totalSpan

                ZStack {
                    Canvas { context, size in
                        let centerX = size.width * 0.5
                        let baselineY = size.height * 0.52

                        for i in 0..<tickCount {
                            let x = centerX + (CGFloat(i) - CGFloat(tickCount - 1) * 0.5) * spacing + shift
                            guard x >= -6, x <= size.width + 6 else { continue }

                            let isMajor = (i % 5 == 0)
                            let tickHeight: CGFloat = isMajor ? 18 : 11
                            let rect = CGRect(
                                x: x - 0.85,
                                y: baselineY - tickHeight * 0.5,
                                width: 1.7,
                                height: tickHeight
                            )

                            let edgeRatio = abs(x - centerX) / max(size.width * 0.5, 1)
                            let edgeAlpha = max(0.0, 1.0 - Double(edgeRatio) * 1.05)

                            // Ticks from 0 up to the active needle carry subtle amber/gold emphasis
                            let tickFraction = Double(i) / Double(tickCount - 1)
                            let isInActiveSpan = tickFraction <= normalized + 0.005
                            let nearNeedle = abs(x - centerX) < spacing * 0.75

                            let color: Color
                            if nearNeedle {
                                color = palette.rulerNeedle.opacity(edgeAlpha)
                            } else if isInActiveSpan {
                                color = palette.rulerTickInactive.opacity(edgeAlpha * (isMajor ? 1.25 : 0.95))
                            } else {
                                color = palette.rulerTickInactive.opacity(edgeAlpha * (isMajor ? 0.90 : 0.55))
                            }

                            context.fill(Path(roundedRect: rect, cornerRadius: 0.85), with: .color(color))
                        }
                    }

                    // Fixed center golden/amber indicator needle (matches video 00:23–00:25)
                    Capsule()
                        .fill(palette.rulerNeedle)
                        .frame(width: 2.2, height: 28)
                        .position(x: width * 0.5, y: geo.size.height * 0.52)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            onDragChanged(Double(drag.translation.width))
                        }
                        .onEnded { _ in
                            onDragEnded()
                        }
                )
            }
            .frame(height: 36)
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
            sourceKey: thumbnailBaseKey
        )
        styleThumbnails = rendered
    }
}

// MARK: - Custom Crisp iOS 27 Texture Icons (`BRILHO` Halo & `GRANULAR` 5×5 Dot Matrix)

/// Concentric dotted radial glow icon matching iOS 27 `BRILHO`.
private struct GlowHaloGlyph: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            let cx = size.width * 0.5
            let cy = size.height * 0.5
            let maxR = min(size.width, size.height) * 0.44

            // Center luminous core circle
            let coreR = maxR * 0.34
            context.fill(
                Path(ellipseIn: CGRect(x: cx - coreR, y: cy - coreR, width: coreR * 2, height: coreR * 2)),
                with: .color(color)
            )

            // Inner ring of 8 dots
            let innerCount = 8
            let innerR = maxR * 0.64
            let innerDotR: CGFloat = 1.25
            for i in 0..<innerCount {
                let angle = (Double(i) / Double(innerCount)) * .pi * 2.0
                let x = cx + CGFloat(cos(angle)) * innerR
                let y = cy + CGFloat(sin(angle)) * innerR
                context.fill(
                    Path(ellipseIn: CGRect(x: x - innerDotR, y: y - innerDotR, width: innerDotR * 2, height: innerDotR * 2)),
                    with: .color(color.opacity(0.88))
                )
            }

            // Outer ring of 12 subtle halo dots
            let outerCount = 12
            let outerR = maxR * 0.96
            let outerDotR: CGFloat = 0.95
            for i in 0..<outerCount {
                let angle = (Double(i) / Double(outerCount)) * .pi * 2.0 + (.pi / Double(outerCount))
                let x = cx + CGFloat(cos(angle)) * outerR
                let y = cy + CGFloat(sin(angle)) * outerR
                context.fill(
                    Path(ellipseIn: CGRect(x: x - outerDotR, y: y - outerDotR, width: outerDotR * 2, height: outerDotR * 2)),
                    with: .color(color.opacity(0.60))
                )
            }
        }
    }
}

/// 5×5 dot matrix icon inside circular boundary matching iOS 27 `GRANULAR`.
private struct GrainMatrixGlyph: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            let grid = 5
            let inset: CGFloat = 2.0
            let stepX = (size.width - inset * 2) / CGFloat(grid - 1)
            let stepY = (size.height - inset * 2) / CGFloat(grid - 1)
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let maxDist = hypot(size.width * 0.5, size.height * 0.5)

            for r in 0..<grid {
                for c in 0..<grid {
                    // Skip the 4 extreme corners so the 5×5 matrix reads as a clean circular grain pattern
                    let isCorner = (r == 0 || r == grid - 1) && (c == 0 || c == grid - 1)
                    if isCorner { continue }

                    let x = inset + CGFloat(c) * stepX
                    let y = inset + CGFloat(r) * stepY
                    let dist = hypot(x - center.x, y - center.y) / max(maxDist, 1)
                    let dotR: CGFloat = (r + c).isMultiple(of: 2) ? 1.35 : 1.05
                    let alpha = max(0.45, 1.0 - Double(dist) * 0.45)

                    let rect = CGRect(x: x - dotR, y: y - dotR, width: dotR * 2, height: dotR * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(color.opacity(alpha)))
                }
            }
        }
    }
}

// MARK: - Animatable 11×11 Dot Matrix Canvas (Gaussian Proximity Lens Ripple at 60/120fps)

private struct DotMatrixGridCanvas: View, @MainActor Animatable {
    let puckPosition: CGPoint
    let defaultPosition: CGPoint
    let inset: CGFloat
    let isMonochrome: Bool
    let dotColor: Color
    let ringColor: Color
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

            let lensRadius = Double(min(size.width, size.height) * 0.36)

            for row in 0..<gridCount {
                for col in 0..<gridCount {
                    let x = inset + CGFloat(col) * stepX
                    let y = inset + CGFloat(row) * stepY
                    let dx = Double(x - puckPosition.x)
                    let dy = Double(y - puckPosition.y)
                    let dist = hypot(dx, dy)

                    let isOnAxis = isMonochrome ? (col == centerCol) : (row == activeRow || col == activeCol)
                    let influence = StylePad2DMath.lensInfluence(distance: dist, radius: lensRadius) * lensProgress

                    let baseRadius: CGFloat = isOnAxis ? 1.85 : 1.35
                    let radius = baseRadius + CGFloat(influence) * 3.15

                    let baseAlpha = isOnAxis ? 0.62 : (isMonochrome ? 0.16 : 0.28)
                    let alpha = min(0.95, baseAlpha + influence * 0.56)

                    let dotRect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: dotRect), with: .color(dotColor.opacity(alpha)))
                }
            }

            // Small hollow ring marking the style's calibrated default point
            let ringRadius: CGFloat = 4.2
            let ringRect = CGRect(
                x: defaultPosition.x - ringRadius,
                y: defaultPosition.y - ringRadius,
                width: ringRadius * 2,
                height: ringRadius * 2
            )
            context.stroke(
                Path(ellipseIn: ringRect),
                with: .color(ringColor),
                lineWidth: 1.3
            )
        }
    }
}
