import SwiftUI
import CoreImage
import LuminaEditShared

/// Apple Photos iOS 26-inspired Photographic Styles workspace:
/// - Default state: Live thumbnail carousel with magnetic center snap, `Undertones | Standard | Moods` dividers,
///   edge fade mask, floating uppercase style pill + center indicator dot, and `PERSONALIZAR` capsule.
/// - Customize state: Centered 176x176 2D Dot Matrix Pad (`11x11` Canvas) with Gaussian/cosine proximity lens
///   expansion during drag, and a tactile `− |||||||| +` Palette bar that expands into a precision scrubbing ruler.
public struct StylesPad2DView: View {
    @Environment(ThemeManager.self) private var theme

    let sourceImage: CIImage?
    let sourceCacheKey: String
    @Binding var recipe: EditRecipe
    @Binding var isCustomizingPad: Bool
    let onCommit: () -> Void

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

    @Namespace private var styleTransitionNS

    private let carouselStyles = PhotographicStyleID.carouselOrder
    private let thumbSize: CGFloat = 58
    private let padSize: CGFloat = 176

    public init(
        sourceImage: CIImage?,
        sourceCacheKey: String,
        recipe: Binding<EditRecipe>,
        isCustomizingPad: Binding<Bool>,
        onCommit: @escaping () -> Void
    ) {
        self.sourceImage = sourceImage
        self.sourceCacheKey = sourceCacheKey
        self._recipe = recipe
        self._isCustomizingPad = isCustomizingPad
        self.onCommit = onCommit
        self._centeredStyleID = State(initialValue: recipe.wrappedValue.styleID)
    }

    /// Vibrant accent swatch sampled from the active style's luminous upper-right palette vertex.
    private var styleHighlightColor: Color {
        let profile = recipe.styleID.profile
        if profile.isMonochrome {
            return theme.palette.textPrimary
        }
        return profile.meshPalette[2].swiftUIColor
    }

    private var hasCustomToneOrColor: Bool {
        let profile = recipe.styleID.profile
        return abs(recipe.styleTone - profile.defaultTone) > 0.015
            || abs(recipe.styleColor - profile.defaultColor) > 0.015
    }

    public var body: some View {
        ZStack {
            if isCustomizingPad {
                dotMatrixPadWorkspace
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.92).combined(with: .opacity),
                        removal: .scale(scale: 0.94).combined(with: .opacity)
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

    // MARK: - 3.1 Live Thumbnail Carousel (Default State)

    private var liveThumbnailCarouselWorkspace: some View {
        let palette = theme.palette

        return VStack(spacing: 12) {
            // Floating uppercase style pill + 4x4pt center indicator dot
            VStack(spacing: 6) {
                Text(recipe.styleID.profile.displayName.uppercased())
                    .font(theme.typography.stylePill)
                    .tracking(1.15)
                    .foregroundStyle(palette.textPrimary)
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
            // Symmetric vertical dividers flank Standard so Undertones | Standard | Moods stay visually separated
            // while `.scrollTargetBehavior(.viewAligned)` only snaps onto real style items, dead-center!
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
            .fill(theme.palette.textSecondary.opacity(0.32))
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
                            style.profile.meshPalette[6].swiftUIColor,
                            style.profile.meshPalette[4].swiftUIColor,
                            style.profile.meshPalette[2].swiftUIColor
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

    // MARK: - 3.2 2D Dot Matrix Pad + Palette Precision Ruler (Customize State)

    private var dotMatrixPadWorkspace: some View {
        let palette = theme.palette

        return VStack(spacing: 12) {
            // Clean header row: Style pill + Reset / OK button
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text(recipe.styleID.profile.displayName.uppercased())
                        .font(theme.typography.stylePill)
                        .tracking(1.0)
                        .foregroundStyle(palette.textPrimary)

                    if hasCustomToneOrColor {
                        Text(String(format: "%+.0f / %+.0f", recipe.styleTone * 100, recipe.styleColor * 100))
                            .font(theme.typography.telemetrySmall)
                            .monospacedDigit()
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .luminaGlassCapsule(interactive: false)

                Spacer(minLength: 8)

                if hasCustomToneOrColor {
                    Button {
                        Haptics.detent()
                        let profile = recipe.styleID.profile
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                            recipe.styleTone = profile.defaultTone
                            recipe.styleColor = profile.defaultColor
                        }
                        onCommit()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 30, height: 30)
                            .contentShape(Circle())
                            .luminaGlass(in: Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Redefinir Tom e Cor")
                }

                Button {
                    Haptics.lightTap()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        isCustomizingPad = false
                    }
                } label: {
                    Text("OK")
                        .font(theme.typography.stylePill)
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .contentShape(Capsule())
                        .luminaGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Concluir personalização")
            }

            // Center 176pt stage: 2D Dot Matrix Pad <-> Palette Precision Ruler
            ZStack {
                dotMatrixPad2D
                    .opacity(isScrubbingPalette ? 0.0 : 1.0)
                    .scaleEffect(isScrubbingPalette ? 0.90 : 1.0)
                    .allowsHitTesting(!isScrubbingPalette)

                if isScrubbingPalette {
                    paletteScrubbingRulerOverlay
                        .transition(.scale(scale: 0.94).combined(with: .opacity))
                }
            }
            .frame(height: padSize)
            .animation(.spring(response: 0.30, dampingFraction: 0.82), value: isScrubbingPalette)

            // Compact Palette / Intensity bar (`− |||||||||| +`) with scrubbing interaction
            paletteCompactBar
        }
        .padding(.vertical, 2)
    }

    private var dotMatrixPad2D: some View {
        let profile = recipe.styleID.profile
        let meshColors = profile.meshPalette.map(\.swiftUIColor)
        let norm = StylePad2DMath.normalizedPoint(color: recipe.styleColor, tone: recipe.styleTone)
        let defaultNorm = StylePad2DMath.normalizedPoint(color: profile.defaultColor, tone: profile.defaultTone)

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
                // Multi-point dynamic style gradient
                MeshGradient(width: 3, height: 3, points: points, colors: meshColors)

                // Soft optical vignette inside pad so dots stay legible at edges
                RadialGradient(
                    colors: [Color.clear, Color.black.opacity(0.24)],
                    center: .center,
                    startRadius: w * 0.25,
                    endRadius: w * 0.78
                )
                .allowsHitTesting(false)

                // 11x11 Dot Matrix with Gaussian/cosine proximity lens magnification
                DotMatrixGridCanvas(
                    puckPosition: CGPoint(x: puckX, y: puckY),
                    defaultPosition: CGPoint(x: defaultX, y: defaultY),
                    inset: inset,
                    lensProgress: isDraggingPad ? 1.0 : 0.0
                )
                .allowsHitTesting(false)
                .animation(.spring(response: 0.32, dampingFraction: 0.78), value: isDraggingPad)

                // Active tactile indicator puck: 14pt crisp dot at rest -> 38pt luminous disc while dragging
                let puckDiameter: CGFloat = isDraggingPad ? 38 : 14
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
            .shadow(color: Color.black.opacity(0.28), radius: 14, y: 6)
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
                            detentRadius: 0.08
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
                let profile = recipe.styleID.profile
                withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                    recipe.styleTone = profile.defaultTone
                    recipe.styleColor = profile.defaultColor
                }
                onCommit()
            }
        }
        .frame(width: padSize, height: padSize)
        .accessibilityLabel("Pad 2D de Tom e Cor")
        .accessibilityValue("Tom \(Int((recipe.styleTone * 100).rounded())), Cor \(Int((recipe.styleColor * 100).rounded()))")
    }

    // MARK: - Palette Compact Bar (`− |||||||| +`) & Precision Scrubbing Ruler

    private var paletteCompactBar: some View {
        let palette = theme.palette
        let barCount = 14
        let activeBars = Int((recipe.stylePalette * Double(barCount)).rounded())

        return HStack(spacing: 12) {
            Button {
                Haptics.lightTap()
                recipe.stylePalette = max(0.0, (recipe.stylePalette - 0.05).roundedToTwoDecimals())
                onCommit()
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Diminuir intensidade da paleta")

            // Vertical bar visualizer
            HStack(spacing: 4) {
                ForEach(0..<barCount, id: \.self) { index in
                    let isFilled = index < activeBars
                    Capsule()
                        .fill(isFilled ? styleHighlightColor : palette.textSecondary.opacity(0.26))
                        .frame(width: 2.5, height: isFilled ? 14 : 11)
                        .animation(.easeOut(duration: 0.12), value: activeBars)
                }
            }
            .padding(.horizontal, 4)

            Button {
                Haptics.lightTap()
                recipe.stylePalette = min(1.0, (recipe.stylePalette + 0.05).roundedToTwoDecimals())
                onCommit()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Aumentar intensidade da paleta")
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .contentShape(Capsule())
        .luminaGlassCapsule(interactive: true)
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { drag in
                    if !isScrubbingPalette {
                        isScrubbingPalette = true
                        paletteDragStartValue = recipe.stylePalette
                        lastPaletteStep = Int((recipe.stylePalette * 100.0).rounded())
                        Haptics.lightTap()
                    }
                    let start = paletteDragStartValue ?? recipe.stylePalette
                    let delta = Double(drag.translation.width) / 210.0
                    let next = min(max(start + delta, 0.0), 1.0)
                    recipe.stylePalette = next

                    let step = Int((next * 100.0).rounded())
                    if step != lastPaletteStep {
                        lastPaletteStep = step
                        Haptics.selection()
                    }
                }
                .onEnded { _ in
                    isScrubbingPalette = false
                    paletteDragStartValue = nil
                    lastPaletteStep = nil
                    onCommit()
                }
        )
    }

    private var paletteScrubbingRulerOverlay: some View {
        let palette = theme.palette
        let percentValue = Int((recipe.stylePalette * 100.0).rounded())

        return VStack(spacing: 16) {
            VStack(spacing: 2) {
                Text("\(percentValue)")
                    .font(theme.typography.rulerReadout)
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
                    .contentTransition(.numericText())

                Text("PALETA")
                    .font(theme.typography.telemetrySmall)
                    .tracking(1.4)
                    .foregroundStyle(palette.textSecondary)
            }

            // Long horizontal precision ruler with tall center indicator needle
            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let tickCount = 41
                let spacing: CGFloat = 7.5
                let totalSpan = CGFloat(tickCount - 1) * spacing
                let shift = (0.5 - CGFloat(recipe.stylePalette)) * totalSpan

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
                            let active = CGFloat(i) / CGFloat(tickCount - 1) <= CGFloat(recipe.stylePalette) + 0.01
                            let color = active
                                ? styleHighlightColor.opacity(edgeAlpha * (isMajor ? 0.95 : 0.72))
                                : palette.textSecondary.opacity(edgeAlpha * (isMajor ? 0.55 : 0.30))
                            context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
                        }
                    }

                    // Crisp stationary center needle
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
        let profile = style.profile
        recipe.styleID = style
        recipe.styleTone = profile.defaultTone
        recipe.styleColor = profile.defaultColor
        recipe.stylePalette = profile.defaultPalette
        onCommit()
    }

    private func loadLiveThumbnails() async {
        guard let ci = sourceImage else { return }
        let rendered = await ImagePipeline.shared.renderStyleThumbnailsAsync(
            source: ci,
            baseRecipe: recipe,
            styles: carouselStyles,
            thumbnailDimension: 128,
            sourceKey: sourceCacheKey
        )
        styleThumbnails = rendered
    }
}

/// Animatable 11×11 Dot Matrix Canvas that smoothly drives the Gaussian/cosine lens magnification wave at 60/120fps.
private struct DotMatrixGridCanvas: View, @MainActor Animatable {
    let puckPosition: CGPoint
    let defaultPosition: CGPoint
    let inset: CGFloat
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

            // Nearest grid column/row to active puck so crosshair axes softly illuminate
            let activeCol = Int(((puckPosition.x - inset) / max(stepX, 1)).rounded())
            let activeRow = Int(((puckPosition.y - inset) / max(stepY, 1)).rounded())

            let lensRadius = Double(min(size.width, size.height) * 0.34)

            for row in 0..<gridCount {
                for col in 0..<gridCount {
                    let x = inset + CGFloat(col) * stepX
                    let y = inset + CGFloat(row) * stepY
                    let dx = Double(x - puckPosition.x)
                    let dy = Double(y - puckPosition.y)
                    let dist = hypot(dx, dy)

                    let isOnAxis = (row == activeRow || col == activeCol)
                    let influence = StylePad2DMath.lensInfluence(distance: dist, radius: lensRadius) * lensProgress

                    let baseRadius: CGFloat = isOnAxis ? 1.85 : 1.45
                    let radius = baseRadius + CGFloat(influence) * 2.85

                    let baseAlpha = isOnAxis ? 0.56 : 0.28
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

private extension Double {
    func roundedToTwoDecimals() -> Double {
        (self * 100.0).rounded() / 100.0
    }
}
