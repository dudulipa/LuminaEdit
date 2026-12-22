import SwiftUI
import LuminaEditShared

/// Interactive darkroom crop frame overlay positioned directly over the rendered photo viewport.
public struct CropOverlayView: View {
    @Environment(ThemeManager.self) private var theme

    let imageAspectRatio: CGFloat
    @Binding var recipe: EditRecipe
    let onCommit: () -> Void

    @State private var dragStartRect: NormalizedRect?

    public init(imageAspectRatio: CGFloat, recipe: Binding<EditRecipe>, onCommit: @escaping () -> Void) {
        self.imageAspectRatio = max(imageAspectRatio, 0.1)
        self._recipe = recipe
        self.onCommit = onCommit
    }

    public var body: some View {
        let palette = theme.palette

        GeometryReader { geo in
            let imageFrame = aspectFitFrame(aspect: imageAspectRatio, in: geo.size)
            let crop = recipe.cropRect.clamped()
            let box = CGRect(
                x: imageFrame.minX + CGFloat(crop.x) * imageFrame.width,
                y: imageFrame.minY + CGFloat(crop.y) * imageFrame.height,
                width: CGFloat(crop.width) * imageFrame.width,
                height: CGFloat(crop.height) * imageFrame.height
            )

            ZStack {
                // Dimmed matte outside the active crop box
                Path { path in
                    path.addRect(imageFrame)
                    path.addRect(box)
                }
                .fill(palette.cropMask, style: FillStyle(eoFill: true))
                .allowsHitTesting(false)

                // Rule-of-thirds optical viewfinder lines + border
                Canvas { context, _ in
                    let borderPath = Path(box)
                    context.stroke(borderPath, with: .color(palette.textOnPhoto.opacity(0.80)), lineWidth: 1.0)

                    let thirdW = box.width / 3.0
                    let thirdH = box.height / 3.0
                    var grid = Path()
                    for i in 1...2 {
                        let x = box.minX + thirdW * CGFloat(i)
                        grid.move(to: CGPoint(x: x, y: box.minY))
                        grid.addLine(to: CGPoint(x: x, y: box.maxY))

                        let y = box.minY + thirdH * CGFloat(i)
                        grid.move(to: CGPoint(x: box.minX, y: y))
                        grid.addLine(to: CGPoint(x: box.maxX, y: y))
                    }
                    context.stroke(grid, with: .color(palette.textOnPhoto.opacity(0.35)), lineWidth: 0.5)

                    // Precision corner L-brackets
                    let arm: CGFloat = min(20, min(box.width, box.height) * 0.25)
                    var brackets = Path()
                    // Top-left
                    brackets.move(to: CGPoint(x: box.minX, y: box.minY + arm))
                    brackets.addLine(to: CGPoint(x: box.minX, y: box.minY))
                    brackets.addLine(to: CGPoint(x: box.minX + arm, y: box.minY))
                    // Top-right
                    brackets.move(to: CGPoint(x: box.maxX - arm, y: box.minY))
                    brackets.addLine(to: CGPoint(x: box.maxX, y: box.minY))
                    brackets.addLine(to: CGPoint(x: box.maxX, y: box.minY + arm))
                    // Bottom-left
                    brackets.move(to: CGPoint(x: box.minX, y: box.maxY - arm))
                    brackets.addLine(to: CGPoint(x: box.minX, y: box.maxY))
                    brackets.addLine(to: CGPoint(x: box.minX + arm, y: box.maxY))
                    // Bottom-right
                    brackets.move(to: CGPoint(x: box.maxX - arm, y: box.maxY))
                    brackets.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
                    brackets.addLine(to: CGPoint(x: box.maxX, y: box.maxY - arm))

                    context.stroke(brackets, with: .color(palette.textOnPhoto), lineWidth: 3.0)
                }
                .allowsHitTesting(false)

                // Draggable interior to reposition crop rectangle
                Color.clear
                    .frame(width: max(box.width - 36, 20), height: max(box.height - 36, 20))
                    .contentShape(Rectangle())
                    .position(x: box.midX, y: box.midY)
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                if dragStartRect == nil { dragStartRect = recipe.cropRect }
                                guard let start = dragStartRect, imageFrame.width > 0, imageFrame.height > 0 else { return }
                                let dx = Double(value.translation.width / imageFrame.width)
                                let dy = Double(value.translation.height / imageFrame.height)
                                let nextX = min(max(start.x + dx, 0.0), 1.0 - start.width)
                                let nextY = min(max(start.y + dy, 0.0), 1.0 - start.height)
                                recipe.cropRect = NormalizedRect(x: nextX, y: nextY, width: start.width, height: start.height)
                            }
                            .onEnded { _ in
                                dragStartRect = nil
                                onCommit()
                            }
                    )

                // 4 Corner drag handles (44x44 ergonomic hit areas)
                cornerHandle(left: true, top: true, at: CGPoint(x: box.minX, y: box.minY), in: imageFrame)
                cornerHandle(left: false, top: true, at: CGPoint(x: box.maxX, y: box.minY), in: imageFrame)
                cornerHandle(left: true, top: false, at: CGPoint(x: box.minX, y: box.maxY), in: imageFrame)
                cornerHandle(left: false, top: false, at: CGPoint(x: box.maxX, y: box.maxY), in: imageFrame)
            }
        }
    }

    private func cornerHandle(left: Bool, top: Bool, at point: CGPoint, in imageFrame: CGRect) -> some View {
        Color.clear
            .frame(width: theme.metrics.touchTarget, height: theme.metrics.touchTarget)
            .contentShape(Rectangle())
            .position(point)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if dragStartRect == nil { dragStartRect = recipe.cropRect }
                        guard let start = dragStartRect, imageFrame.width > 0, imageFrame.height > 0 else { return }
                        recipe.cropRect = CropMath.resize(
                            start,
                            movingLeft: left,
                            movingTop: top,
                            dx: Double(value.translation.width / imageFrame.width),
                            dy: Double(value.translation.height / imageFrame.height),
                            ratio: lockedNormalizedRatio
                        )
                    }
                    .onEnded { _ in
                        dragStartRect = nil
                        onCommit()
                    }
            )
    }

    private var lockedNormalizedRatio: Double? {
        guard let target = recipe.aspectRatio.ratioValue else {
            return recipe.aspectRatio == .original ? 1.0 : nil
        }
        return target / Double(imageAspectRatio)
    }

    private func aspectFitFrame(aspect: CGFloat, in container: CGSize) -> CGRect {
        guard container.width > 0, container.height > 0 else { return .zero }
        let containerAspect = container.width / container.height
        if aspect > containerAspect {
            let w = container.width
            let h = w / aspect
            return CGRect(x: 0, y: (container.height - h) * 0.5, width: w, height: h)
        } else {
            let h = container.height
            let w = h * aspect
            return CGRect(x: (container.width - w) * 0.5, y: 0, width: w, height: h)
        }
    }
}

/// Rotate, flip, straighten and aspect ratio.
public struct CropControlsTray: View {
    @Environment(ThemeManager.self) private var theme

    let imageAspectRatio: CGFloat
    @Binding var recipe: EditRecipe
    let onCommit: () -> Void

    public init(imageAspectRatio: CGFloat, recipe: Binding<EditRecipe>, onCommit: @escaping () -> Void) {
        self.imageAspectRatio = max(imageAspectRatio, 0.1)
        self._recipe = recipe
        self.onCommit = onCommit
    }

    public var body: some View {
        let metrics = theme.metrics

        VStack(spacing: metrics.spacingSM) {
            GlassEffectContainer(spacing: metrics.spacingXS) {
                HStack(spacing: metrics.spacingXS) {
                    geometryButton("rotate.right", "Girar 90 graus") {
                        // The frame turns with the photo: a new image shape needs the chosen aspect fitted again
                        // The pipeline turns before it mirrors, so with a single mirror the turn runs the other way
                        recipe.quarterTurns = (recipe.quarterTurns + (recipe.flipHorizontal != recipe.flipVertical ? 3 : 1)) % 4
                        recipe.cropRect = CropMath.centeredRect(for: recipe.aspectRatio, imageAspect: 1 / Double(imageAspectRatio))
                    }
                    geometryButton("arrow.left.and.right.righttriangle.left.righttriangle.right", "Espelhar na horizontal", isActive: recipe.flipHorizontal) {
                        recipe.flipHorizontal.toggle()
                        recipe.cropRect.x = 1 - recipe.cropRect.x - recipe.cropRect.width
                    }
                    geometryButton("arrow.up.and.down.righttriangle.up.righttriangle.down", "Espelhar na vertical", isActive: recipe.flipVertical) {
                        recipe.flipVertical.toggle()
                        recipe.cropRect.y = 1 - recipe.cropRect.y - recipe.cropRect.height
                    }
                    Spacer()
                    geometryButton("arrow.counterclockwise", "Redefinir recorte", isDisabled: !recipe.hasGeometryEdits) {
                        recipe.straightenAngle = 0
                        recipe.quarterTurns = 0
                        recipe.flipHorizontal = false
                        recipe.flipVertical = false
                        recipe.aspectRatio = .original
                        recipe.cropRect = .full
                    }
                }
            }

            PrecisionDial(
                title: "Endireitar",
                value: $recipe.straightenAngle,
                range: -45...45,
                tickCount: 91,
                displayMultiplier: 1,
                decimals: 1,
                unit: "°",
                onCommit: onCommit
            )

            aspectRatioRow
        }
    }

    private var aspectRatioRow: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: metrics.spacingXXS) {
                ForEach(AspectRatioPreset.allCases) { preset in
                    let isSelected = recipe.aspectRatio == preset
                    Button {
                        Haptics.selection()
                        withAnimation(.snappy(duration: 0.25)) {
                            recipe.aspectRatio = preset
                            // "Livre" keeps the current frame and only unlocks it
                            if preset != .free {
                                recipe.cropRect = CropMath.centeredRect(for: preset, imageAspect: Double(imageAspectRatio))
                            }
                        }
                        onCommit()
                    } label: {
                        Text(preset.displayName)
                            .font(theme.typography.stylePill)
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                            .padding(.horizontal, metrics.spacingSM)
                            .frame(height: metrics.segmentHeight)
                            .background(isSelected ? palette.glassSelectionFill : .clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }

    private func geometryButton(
        _ icon: String,
        _ label: String,
        isActive: Bool = false,
        isDisabled: Bool = false,
        change: @escaping () -> Void
    ) -> some View {
        LuminaGlassIconOrb(systemName: icon, accessibilityLabel: label, isActive: isActive, isDisabled: isDisabled) {
            change()
            onCommit()
        }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
