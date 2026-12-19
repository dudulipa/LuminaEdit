import SwiftUI

/// Optional discreet live RGB histogram backed by `CIAreaHistogram`.
public struct LiveHistogramView: View {
    @Environment(ThemeManager.self) private var theme

    let histogram: RGBHistogramData

    public init(histogram: RGBHistogramData) {
        self.histogram = histogram
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        Canvas { context, size in
            guard histogram.binCount > 1 else { return }

            func drawChannel(_ bins: [Float], color: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                let stepX = size.width / CGFloat(histogram.binCount - 1)
                for i in 0..<histogram.binCount {
                    let x = CGFloat(i) * stepX
                    let y = size.height * (1.0 - CGFloat(min(max(bins[i], 0), 1)))
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()

                context.fill(path, with: .color(color.opacity(0.32)))
                context.stroke(path, with: .color(color.opacity(0.85)), lineWidth: 1.0)
            }

            drawChannel(histogram.red, color: palette.histogramRed)
            drawChannel(histogram.green, color: palette.histogramGreen)
            drawChannel(histogram.blue, color: palette.histogramBlue)
        }
        .frame(width: 118, height: 42)
        .padding(.horizontal, metrics.spacingXS)
        .padding(.vertical, 6)
        .luminaGlassCard(cornerRadius: metrics.radiusSM, interactive: false)
        .allowsHitTesting(false)
        .accessibilityLabel("Histograma RGB ao vivo")
    }
}
