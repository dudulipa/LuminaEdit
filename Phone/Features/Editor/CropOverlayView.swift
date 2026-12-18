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
                    context.stroke(borderPath, with: .color(palette.textOnPhoto.opacity(0.90)), lineWidth: 1.2)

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
                    context.stroke(grid, with: .color(palette.textOnPhoto.opacity(0.32)), lineWidth: 0.7)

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

                    context.stroke(brackets, with: .color(palette.accent), lineWidth: 3.0)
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
                cornerHandle(corner: .topLeft, at: CGPoint(x: box.minX, y: box.minY), in: imageFrame)
                cornerHandle(corner: .topRight, at: CGPoint(x: box.maxX, y: box.minY), in: imageFrame)
                cornerHandle(corner: .bottomLeft, at: CGPoint(x: box.minX, y: box.maxY), in: imageFrame)
                cornerHandle(corner: .bottomRight, at: CGPoint(x: box.maxX, y: box.maxY), in: imageFrame)
            }
        }
    }

    private enum Corner {
        case topLeft, topRight, bottomLeft, bottomRight
    }

    private func cornerHandle(corner: Corner, at point: CGPoint, in imageFrame: CGRect) -> some View {
        Color.clear
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(point)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if dragStartRect == nil { dragStartRect = recipe.cropRect }
                        guard let start = dragStartRect, imageFrame.width > 0, imageFrame.height > 0 else { return }
                        let dx = Double(value.translation.width / imageFrame.width)
                        let dy = Double(value.translation.height / imageFrame.height)
                        let minSize = 0.16

                        var x = start.x
                        var y = start.y
                        var w = start.width
                        var h = start.height

                        switch corner {
                        case .topLeft:
                            let clampedDX = min(dx, start.width - minSize)
                            let clampedDY = min(dy, start.height - minSize)
                            x = max(0, start.x + clampedDX)
                            y = max(0, start.y + clampedDY)
                            w = (start.x + start.width) - x
                            h = (start.y + start.height) - y

                        case .topRight:
                            let clampedDY = min(dy, start.height - minSize)
                            y = max(0, start.y + clampedDY)
                            w = min(1.0 - start.x, max(minSize, start.width + dx))
                            h = (start.y + start.height) - y

                        case .bottomLeft:
                            let clampedDX = min(dx, start.width - minSize)
                            x = max(0, start.x + clampedDX)
                            w = (start.x + start.width) - x
                            h = min(1.0 - start.y, max(minSize, start.height + dy))

                        case .bottomRight:
                            w = min(1.0 - start.x, max(minSize, start.width + dx))
                            h = min(1.0 - start.y, max(minSize, start.height + dy))
                        }

                        // Enforce locked aspect ratio if selected
                        if let targetRatio = lockedNormalizedRatio {
                            let desiredH = w / targetRatio
                            if desiredH <= (1.0 - y) && desiredH >= minSize {
                                h = desiredH
                            } else {
                                w = min(1.0 - x, max(minSize, h * targetRatio))
                            }
                        }

                        recipe.cropRect = NormalizedRect(x: x, y: y, width: w, height: h).clamped(minSize: minSize)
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

/// Bottom tray controls for straighten angle, aspect ratios, 90-degree rotation, and flips.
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
        let palette = theme.palette
        let metrics = theme.metrics

        VStack(spacing: metrics.spacingSM) {
            // Precision straighten dial (-45 to +45 degrees)
            HapticSlider(
                title: "Endireitar",
                value: $recipe.straightenAngle,
                range: -45.0...45.0,
                defaultValue: 0.0,
                unitSuffix: "°",
                displayMultiplier: 1.0,
                decimals: 1,
                onCommit: onCommit
            )

            // Quick geometry action pills (Rotate, Flip H, Flip V, Reset)
            HStack(spacing: metrics.spacingXS) {
                geometryActionButton(icon: "rotate.right", label: "90°") {
                    recipe.quarterTurns = (recipe.quarterTurns + 1) % 4
                    recipe.cropRect = .full
                    onCommit()
                }
                geometryActionButton(icon: "arrow.left.and.right.righttriangle.left.righttriangle.right", label: "Espelhar H", active: recipe.flipHorizontal) {
                    recipe.flipHorizontal.toggle()
                    onCommit()
                }
                geometryActionButton(icon: "arrow.up.and.down.righttriangle.up.righttriangle.down", label: "Espelhar V", active: recipe.flipVertical) {
                    recipe.flipVertical.toggle()
                    onCommit()
                }
                geometryActionButton(icon: "arrow.counterclockwise", label: "Zerar", disabled: !recipe.hasGeometryEdits) {
                    recipe.straightenAngle = 0
                    recipe.quarterTurns = 0
                    recipe.flipHorizontal = false
                    recipe.flipVertical = false
                    recipe.aspectRatio = .original
                    recipe.cropRect = .full
                    onCommit()
                }
            }

            // Aspect Ratio Presets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(AspectRatioPreset.allCases) { preset in
                        let selected = (recipe.aspectRatio == preset)
                        Button {
                            Haptics.selection()
                            applyAspectRatio(preset)
                        } label: {
                            Text(preset.displayName)
                                .font(theme.typography.telemetrySmall)
                                .monospacedDigit()
                                .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule().fill(selected ? palette.glassSelectionFill : palette.surfaceElevated)
                                )
                                .overlay(
                                    Capsule().strokeBorder(selected ? palette.accent : palette.hairline, lineWidth: selected ? 1.0 : metrics.hairline)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func geometryActionButton(
        icon: String,
        label: String,
        active: Bool = false,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return Button {
            Haptics.lightTap()
            action()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(theme.typography.label)
                Text(label)
                    .font(theme.typography.micro)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(disabled ? palette.textTertiary : (active ? palette.accent : palette.textPrimary))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous)
                    .fill(active ? palette.glassSelectionFill : palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous)
                    .strokeBorder(active ? palette.accent : palette.hairline, lineWidth: active ? 1.0 : metrics.hairline)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
    }

    private func applyAspectRatio(_ preset: AspectRatioPreset) {
        recipe.aspectRatio = preset
        guard let target = preset.ratioValue else {
            if preset == .original {
                recipe.cropRect = .full
            }
            onCommit()
            return
        }

        let currentAspect = Double(imageAspectRatio)
        let normW: Double
        let normH: Double
        if target > currentAspect {
            normW = 1.0
            normH = min(1.0, currentAspect / target)
        } else {
            normH = 1.0
            normW = min(1.0, target / currentAspect)
        }
        recipe.cropRect = NormalizedRect(
            x: (1.0 - normW) * 0.5,
            y: (1.0 - normH) * 0.5,
            width: normW,
            height: normH
        ).clamped()
        onCommit()
    }
}
