import SwiftUI
import MetalKit
import CoreImage
import LuminaEditShared

/// 60/120fps GPU viewport backed by `MTKView` with Adaptive HDR / EDR (`rgba16Float` when supported),
/// pinch-to-zoom, pan, double-tap fit and hold-to-compare. `sourceImage` must already be a viewport-sized bitmap.
public struct MetalCanvasView: UIViewRepresentable {
    public let sourceImage: CIImage
    public let semanticMasks: SemanticMaskSet?
    public let recipe: EditRecipe
    public let applyGeometry: Bool
    public let enableHDR: Bool
    public let backgroundColor: UIColor
    /// Off while cropping: the crop frame is drawn over the fitted photo, so a zoomed photo would not match it.
    public let allowsZoom: Bool
    @Binding public var isComparingOriginal: Bool

    public init(
        sourceImage: CIImage,
        semanticMasks: SemanticMaskSet? = nil,
        recipe: EditRecipe,
        applyGeometry: Bool = true,
        enableHDR: Bool = false,
        backgroundColor: UIColor,
        allowsZoom: Bool = true,
        isComparingOriginal: Binding<Bool>
    ) {
        self.sourceImage = sourceImage
        self.semanticMasks = semanticMasks
        self.recipe = recipe
        self.applyGeometry = applyGeometry
        self.enableHDR = enableHDR
        self.backgroundColor = backgroundColor
        self.allowsZoom = allowsZoom
        self._isComparingOriginal = isComparingOriginal
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: ImagePipeline.shared.device)
        view.delegate = context.coordinator
        view.framebufferOnly = false
        view.preferredFramesPerSecond = 120
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.contentMode = .scaleAspectFit
        view.backgroundColor = backgroundColor
        view.clearColor = Self.clearColor(from: backgroundColor)
        view.isMultipleTouchEnabled = true

        Self.configureDynamicRange(for: view, enableHDR: enableHDR)

        // Pinch-to-zoom
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pinch)

        // Pan while zoomed
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 2
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)

        // Double tap to reset zoom/pan
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        view.addGestureRecognizer(doubleTap)

        // Long press for instant Before / After comparison
        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.22
        longPress.allowableMovement = 14
        view.addGestureRecognizer(longPress)

        context.coordinator.mtkView = view
        context.coordinator.update(from: self)
        return view
    }

    public func updateUIView(_ uiView: MTKView, context: Context) {
        uiView.backgroundColor = backgroundColor
        uiView.clearColor = Self.clearColor(from: backgroundColor)
        Self.configureDynamicRange(for: uiView, enableHDR: enableHDR)
        context.coordinator.parent = self
        context.coordinator.update(from: self)
    }

    private static func configureDynamicRange(for view: MTKView, enableHDR: Bool) {
        #if targetEnvironment(simulator)
        view.colorPixelFormat = .bgra8Unorm
        if let metalLayer = view.layer as? CAMetalLayer {
            metalLayer.wantsExtendedDynamicRangeContent = false
            metalLayer.colorspace = ImagePipeline.shared.displayColorSpace
        }
        #else
        if enableHDR {
            view.colorPixelFormat = .rgba16Float
            if let metalLayer = view.layer as? CAMetalLayer {
                metalLayer.wantsExtendedDynamicRangeContent = true
                metalLayer.colorspace = ImagePipeline.shared.edrDisplayColorSpace
            }
        } else {
            view.colorPixelFormat = .bgra8Unorm
            if let metalLayer = view.layer as? CAMetalLayer {
                metalLayer.wantsExtendedDynamicRangeContent = false
                metalLayer.colorspace = ImagePipeline.shared.displayColorSpace
            }
        }
        #endif
    }

    private static func clearColor(from uiColor: UIColor) -> MTLClearColor {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return MTLClearColor(red: Double(r), green: Double(g), blue: Double(b), alpha: 1.0)
    }

    @MainActor
    public final class Coordinator: NSObject, MTKViewDelegate, UIGestureRecognizerDelegate {
        var parent: MetalCanvasView
        weak var mtkView: MTKView?

        private var lastSource: CIImage?
        private var lastSkinMask: CIImage?
        private var currentImage: CIImage?

        private var zoomScale: CGFloat = 1.0
        private var panOffset: CGSize = .zero
        private var pinchStartScale: CGFloat = 1.0
        private var panStartOffset: CGSize = .zero

        private var lastRecipe: EditRecipe?
        private var lastApplyGeometry: Bool = true
        private var lastComparing: Bool = false

        init(parent: MetalCanvasView) {
            self.parent = parent
        }

        func update(from view: MetalCanvasView) {
            if !view.allowsZoom {
                zoomScale = 1.0
                panOffset = .zero
            }
            // Compare identity, not size: two photos with the same dimensions are still different photos
            let needsRecompute = lastSource !== view.sourceImage
                || lastSkinMask !== view.semanticMasks?.skinMask
                || lastRecipe != view.recipe
                || lastApplyGeometry != view.applyGeometry
                || lastComparing != view.isComparingOriginal

            if needsRecompute {
                if view.isComparingOriginal {
                    var originalRecipe = EditRecipe.neutral
                    if view.applyGeometry {
                        originalRecipe.straightenAngle = view.recipe.straightenAngle
                        originalRecipe.quarterTurns = view.recipe.quarterTurns
                        originalRecipe.flipHorizontal = view.recipe.flipHorizontal
                        originalRecipe.flipVertical = view.recipe.flipVertical
                        originalRecipe.cropRect = view.recipe.cropRect
                    }
                    currentImage = ImagePipeline.shared.renderCIImage(
                        source: view.sourceImage,
                        recipe: originalRecipe,
                        masks: nil,
                        applyGeometry: view.applyGeometry,
                        includeMetalPost: false
                    )
                } else {
                    currentImage = ImagePipeline.shared.renderCIImage(
                        source: view.sourceImage,
                        recipe: view.recipe,
                        masks: view.semanticMasks,
                        applyGeometry: view.applyGeometry
                    )
                }

                lastSource = view.sourceImage
                lastSkinMask = view.semanticMasks?.skinMask
                lastRecipe = view.recipe
                lastApplyGeometry = view.applyGeometry
                lastComparing = view.isComparingOriginal
            }
            mtkView?.setNeedsDisplay()
        }

        // MARK: - Gestures

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            (gestureRecognizer is UIPinchGestureRecognizer && otherGestureRecognizer is UIPanGestureRecognizer)
                || (gestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer is UIPinchGestureRecognizer)
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard parent.allowsZoom else { return }
            switch gesture.state {
            case .began:
                pinchStartScale = zoomScale
            case .changed:
                zoomScale = min(max(pinchStartScale * gesture.scale, 1.0), 6.0)
                if zoomScale <= 1.02 {
                    panOffset = .zero
                }
                mtkView?.setNeedsDisplay()
            case .ended, .cancelled:
                if zoomScale < 1.05 {
                    zoomScale = 1.0
                    panOffset = .zero
                    Haptics.lightTap()
                }
                mtkView?.setNeedsDisplay()
            default:
                break
            }
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard zoomScale > 1.02, let view = mtkView else { return }
            let translation = gesture.translation(in: view)
            switch gesture.state {
            case .began:
                panStartOffset = panOffset
            case .changed:
                let maxX = view.bounds.width * (zoomScale - 1.0) * 0.55
                let maxY = view.bounds.height * (zoomScale - 1.0) * 0.55
                let nextX = min(max(panStartOffset.width + translation.x, -maxX), maxX)
                let nextY = min(max(panStartOffset.height + translation.y, -maxY), maxY)
                panOffset = CGSize(width: nextX, height: nextY)
                mtkView?.setNeedsDisplay()
            default:
                break
            }
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard parent.allowsZoom else { return }
            Haptics.lightTap()
            if zoomScale > 1.1 {
                zoomScale = 1.0
                panOffset = .zero
            } else {
                zoomScale = 2.4
            }
            mtkView?.setNeedsDisplay()
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began:
                Haptics.detent()
                parent.isComparingOriginal = true
            case .ended, .cancelled, .failed:
                parent.isComparingOriginal = false
            default:
                break
            }
        }

        // MARK: - MTKViewDelegate

        public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            view.setNeedsDisplay()
        }

        public func draw(in view: MTKView) {
            guard let image = currentImage,
                  let commandQueue = ImagePipeline.shared.commandQueue,
                  let commandBuffer = commandQueue.makeCommandBuffer(),
                  let drawable = view.currentDrawable else {
                return
            }

            let drawableSize = view.drawableSize
            guard drawableSize.width > 1, drawableSize.height > 1 else { return }
            let drawableBounds = CGRect(origin: .zero, size: drawableSize)

            let imgExtent = image.extent
            guard imgExtent.width > 0, imgExtent.height > 0 else { return }

            let availW = max(drawableSize.width, 1)
            let availH = max(drawableSize.height, 1)
            let fitScale = min(availW / imgExtent.width, availH / imgExtent.height)
            let finalScale = fitScale * zoomScale

            let scaledW = imgExtent.width * finalScale
            let scaledH = imgExtent.height * finalScale
            let pixelScale = view.contentScaleFactor
            let tx = (drawableSize.width - scaledW) * 0.5 + panOffset.width * pixelScale
            let ty = (drawableSize.height - scaledH) * 0.5 - panOffset.height * pixelScale

            let fittedRect = CGRect(x: tx, y: ty, width: scaledW, height: scaledH).integral
            let transformed = image
                .transformed(by: CGAffineTransform(translationX: -imgExtent.origin.x, y: -imgExtent.origin.y))
                .transformed(by: CGAffineTransform(scaleX: finalScale, y: finalScale))
                .transformed(by: CGAffineTransform(translationX: tx, y: ty))
                .cropped(to: fittedRect)

            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
            parent.backgroundColor.getRed(&r, green: &g, blue: &b, alpha: &a)
            let bgImage = CIImage(color: CIColor(red: r, green: g, blue: b, alpha: 1.0)).cropped(to: drawableBounds)
            let composited = transformed.composited(over: bgImage).cropped(to: drawableBounds)

            let renderSpace: CGColorSpace = (view.colorPixelFormat == .rgba16Float)
                ? ImagePipeline.shared.edrDisplayColorSpace
                : ImagePipeline.shared.displayColorSpace

            ImagePipeline.shared.ciContext.render(
                composited,
                to: drawable.texture,
                commandBuffer: commandBuffer,
                bounds: drawableBounds,
                colorSpace: renderSpace
            )

            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}
