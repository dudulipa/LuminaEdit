import SwiftUI

/// Horizontal ruler shared by every dial: ticks slide under a fixed needle, filled between the default value and the needle.
struct PrecisionRuler: View {
    @Environment(ThemeManager.self) private var theme

    /// Distance between ticks. Dragging one tick moves the ruler exactly one tick, so it stays under the finger.
    static let tickSpacing: CGFloat = 7.2

    let fraction: Double
    var originFraction: Double = 0
    var tickCount = 51

    static func span(tickCount: Int) -> CGFloat { CGFloat(tickCount - 1) * tickSpacing }

    var body: some View {
        let palette = theme.palette

        Canvas { context, size in
            let centerX = size.width / 2
            let centerY = size.height / 2
            let last = Double(tickCount - 1)
            let filled = min(fraction, originFraction)...max(fraction, originFraction)

            for i in 0..<tickCount {
                let position = Double(i) / last
                let x = centerX + CGFloat(position - fraction) * Self.span(tickCount: tickCount)
                guard x > -4, x < size.width + 4 else { continue }
                let isMajor = i.isMultiple(of: 5)
                let height: CGFloat = isMajor ? 16 : 10
                let fade = max(0, 1 - Double(abs(x - centerX) / (size.width / 2)))
                let isFilled = filled.upperBound - filled.lowerBound > 0.001 && filled.contains(position)
                let color = isFilled ? palette.accent : (isMajor ? palette.textPrimary : palette.textSecondary)
                context.fill(
                    Path(roundedRect: CGRect(x: x - 0.75, y: centerY - height / 2, width: 1.5, height: height), cornerRadius: 0.75),
                    with: .color(color.opacity(fade * (isFilled ? 1 : 0.55)))
                )
            }

            context.fill(
                Path(roundedRect: CGRect(x: centerX - 1.1, y: centerY - 14, width: 2.2, height: 28), cornerRadius: 1.1),
                with: .color(palette.textPrimary)
            )
        }
        .contentShape(Rectangle())
        .accessibilityHidden(true)
    }
}

/// Tactile dial: name + tabular value over the ruler, haptic detent at the default value, double tap to reset.
struct PrecisionDial: View {
    @Environment(ThemeManager.self) private var theme

    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var defaultValue = 0.0
    var tickCount = 51
    var displayMultiplier = 100.0
    var decimals = 0
    var unit = ""
    let onCommit: () -> Void

    /// Keyed by touch location: a drag cancelled by the system never reports `onEnded`.
    @State private var dragOrigin: (location: CGPoint, value: Double)?
    @State private var lastTick: Int?

    private var span: Double { range.upperBound - range.lowerBound }

    private var formattedValue: String {
        let shown = value * displayMultiplier
        let number = shown.formatted(
            .number.precision(.fractionLength(decimals))
                .sign(strategy: range.lowerBound < 0 ? .always(includingZero: false) : .automatic)
                .locale(Locale(identifier: "pt_BR"))
        )
        return number + unit
    }

    var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        VStack(spacing: metrics.spacingXXS) {
            HStack(alignment: .firstTextBaseline, spacing: metrics.spacingXS) {
                Text(title.uppercased())
                    .font(theme.typography.liveReadoutLabel)
                    .tracking(metrics.labelTracking)
                    .foregroundStyle(palette.textSecondary)
                Text(formattedValue)
                    .font(theme.typography.dialReadout)
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
                    .contentTransition(.numericText())
            }
            .lineLimit(1)

            PrecisionRuler(
                fraction: (value - range.lowerBound) / span,
                originFraction: (defaultValue - range.lowerBound) / span,
                tickCount: tickCount
            )
            .frame(height: metrics.rulerHeight)
        }
        .contentShape(Rectangle())
        .gesture(
            // A minimum distance leaves plain taps to the double-tap reset
            DragGesture(minimumDistance: 3)
                .onChanged(drag)
                .onEnded { _ in
                    dragOrigin = nil
                    lastTick = nil
                    onCommit()
                }
        )
        .onTapGesture(count: 2) {
            guard value != defaultValue else { return }
            Haptics.detent()
            withAnimation(.snappy(duration: 0.25)) {
                value = defaultValue
            }
            onCommit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(formattedValue)
        .accessibilityAdjustableAction { direction in
            let step = span / 40
            value = min(max(value + (direction == .increment ? step : -step), range.lowerBound), range.upperBound)
            onCommit()
        }
    }

    private func drag(_ gesture: DragGesture.Value) {
        if dragOrigin?.location != gesture.startLocation {
            dragOrigin = (gesture.startLocation, value)
        }
        guard let origin = dragOrigin else { return }
        let travel = Double(gesture.translation.width / PrecisionRuler.span(tickCount: tickCount)) * span
        var next = min(max(origin.value - travel, range.lowerBound), range.upperBound)

        let wasOnDefault = value == defaultValue
        if abs(next - defaultValue) <= span * 0.012 {
            next = defaultValue
            if !wasOnDefault { Haptics.detent() }
        }
        let tick = Int(((next - range.lowerBound) / span * Double(tickCount - 1)).rounded())
        if tick != lastTick {
            if lastTick != nil, next != defaultValue { Haptics.selection() }
            lastTick = tick
        }
        value = next
    }
}
