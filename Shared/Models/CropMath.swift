import Foundation

/// Crop frame geometry in normalized image coordinates (origin top-left).
/// `ratio` is width / height in those coordinates, i.e. the wanted aspect divided by the image aspect.
public enum CropMath {
    /// Largest centred frame with the preset's aspect; the full image for `free` and `original`.
    public static func centeredRect(for preset: AspectRatioPreset, imageAspect: Double) -> NormalizedRect {
        guard let aspect = preset.ratioValue, imageAspect > 0 else { return .full }
        let ratio = aspect / imageAspect
        let width = min(1.0, ratio)
        let height = min(1.0, 1.0 / ratio)
        return NormalizedRect(x: (1.0 - width) / 2, y: (1.0 - height) / 2, width: width, height: height)
    }

    /// Moves one corner by (dx, dy). The opposite corner never moves, with or without a locked ratio.
    public static func resize(
        _ start: NormalizedRect,
        movingLeft: Bool,
        movingTop: Bool,
        dx: Double,
        dy: Double,
        ratio: Double? = nil,
        minSize: Double = 0.16
    ) -> NormalizedRect {
        let maxWidth = movingLeft ? start.x + start.width : 1.0 - start.x
        let maxHeight = movingTop ? start.y + start.height : 1.0 - start.y
        var width = min(max(start.width + (movingLeft ? -dx : dx), minSize), maxWidth)
        var height = min(max(start.height + (movingTop ? -dy : dy), minSize), maxHeight)
        if let ratio, ratio > 0 {
            width = max(width, height * ratio)
            width = max(width, minSize, minSize * ratio)
            width = min(width, maxWidth, maxHeight * ratio)
            height = width / ratio
        }
        return NormalizedRect(
            x: movingLeft ? start.x + start.width - width : start.x,
            y: movingTop ? start.y + start.height - height : start.y,
            width: width,
            height: height
        )
    }
}
