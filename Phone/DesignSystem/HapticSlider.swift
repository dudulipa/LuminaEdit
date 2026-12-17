import SwiftUI

/// Precision darkroom slider with tactile zero detent, tick marks, tabular readout, and double-tap reset.
public struct HapticSlider: View {
    @Environment(ThemeManager.self) private var theme

    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    let unitSuffix: String
    let displayMultiplier: Double
    let decimals: Int
    let onCommit: () -> Void

    @State private var isDragging = false
    @State private var lastTickBucket: Int?
    @State private var crossedDetent = false

    public init(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        defaultValue: Double = 0.0,
        unitSuffix: String = "",
        displayMultiplier: Double = 100.0,
        decimals: Int = 0,
        onCommit: @escaping () -> Void = {}
    ) {
        self.title = title
        self._value = value
        self.range = range
        self.defaultValue = defaultValue
        self.unitSuffix = unitSuffix
        self.displayMultiplier = displayMultiplier
        self.decimals = decimals
        self.onCommit = onCommit
    }

    private var isModified: Bool {
        abs(value - defaultValue) > 0.004
    }

    private var formattedValue: String {
        let scaled = value * displayMultiplier
        let format = "%.\(decimals)f"
        let magnitude = String(format: format, abs(scaled) < 0.005 ? 0.0 : scaled)
        let prefix = (range.lowerBound < 0 && scaled > 0.005) ? "+" : ""
        return "\(prefix)\(magnitude)\(unitSuffix)"
    }

    private func normalized(_ v: Double) -> CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat((min(max(v, range.lowerBound), range.upperBound) - range.lowerBound) / span)
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        VStack(alignment: .leading, spacing: metrics.spacingXS) {
            HStack(spacing: metrics.spacingXS) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(theme.typography.label)
                        .foregroundStyle(isDragging ? palette.textPrimary : palette.textSecondary)
                        .lineLimit(1)

                    if isModified {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 5, height: 5)
                            .transition(.scale.combined(with: .opacity))
                    }
                }

                Spacer(minLength: metrics.spacingXS)

                Text(formattedValue)
                    .font(theme.typography.telemetry)
                    .monospacedDigit()
                    .foregroundStyle(isModified ? palette.accent : palette.textTertiary)
                    .contentTransition(.numericText())
            }

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let thumbSize: CGFloat = isDragging ? 22 : 18
                let usableWidth = max(width - thumbSize, 1)
                let currentFraction = normalized(value)
                let defaultFraction = normalized(defaultValue)
                let thumbX = thumbSize / 2 + currentFraction * usableWidth
                let originX = thumbSize / 2 + defaultFraction * usableWidth

                ZStack(alignment: .leading) {
                    // Subtle optical tick marks
                    HStack(spacing: 0) {
                        ForEach(0..<25, id: \.self) { index in
                            let isMajor = index % 6 == 0
                            Rectangle()
                                .fill(isMajor ? palette.hairlineStrong : palette.hairline)
                                .frame(width: 1, height: isMajor ? 8 : 4)
                            if index < 24 {
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .padding(.horizontal, thumbSize / 2)

                    // Base track
                    Capsule()
                        .fill(palette.surfaceSubtle)
                        .frame(height: 3)
                        .padding(.horizontal, thumbSize / 2)

                    // Active fill from defaultValue to current value
                    let fillMin = min(originX, thumbX)
                    let fillWidth = max(abs(thumbX - originX), 2)
                    Capsule()
                        .fill(palette.accent)
                        .frame(width: fillWidth, height: 3.5)
                        .offset(x: fillMin)

                    // Center / default detent indicator
                    if range.lowerBound < defaultValue && defaultValue < range.upperBound {
                        Capsule()
                            .fill(isModified ? palette.textSecondary : palette.textTertiary)
                            .frame(width: 2, height: 10)
                            .position(x: originX, y: geo.size.height / 2)
                    }

                    // Machined optical thumb
                    Circle()
                        .fill(palette.surface)
                        .frame(width: thumbSize, height: thumbSize)
                        .overlay(
                            Circle()
                                .strokeBorder(isDragging || isModified ? palette.accent : palette.textSecondary, lineWidth: isDragging ? 2.5 : 1.75)
                        )
                        .shadow(color: Color.black.opacity(0.22), radius: isDragging ? 6 : 3, y: 1)
                        .position(x: thumbX, y: geo.size.height / 2)
                        .animation(.interactiveSpring(response: 0.18, dampingFraction: 0.78), value: isDragging)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            if !isDragging {
                                isDragging = true
                            }
                            let rawFraction = (drag.location.x - thumbSize / 2) / usableWidth
                            let clampedFraction = min(max(Double(rawFraction), 0.0), 1.0)
                            let span = range.upperBound - range.lowerBound
                            var nextValue = range.lowerBound + clampedFraction * span

                            // Magnetic detent near defaultValue (e.g. 0.0)
                            let detentThreshold = span * 0.022
                            if abs(nextValue - defaultValue) <= detentThreshold {
                                nextValue = defaultValue
                                if !crossedDetent {
                                    Haptics.detent()
                                    crossedDetent = true
                                }
                            } else {
                                crossedDetent = false
                                let bucket = Int((clampedFraction * 40.0).rounded())
                                if bucket != lastTickBucket {
                                    lastTickBucket = bucket
                                    Haptics.selection()
                                }
                            }
                            value = nextValue
                        }
                        .onEnded { _ in
                            isDragging = false
                            lastTickBucket = nil
                            crossedDetent = false
                            onCommit()
                        }
                )
                .onTapGesture(count: 2) {
                    if isModified {
                        Haptics.detent()
                        value = defaultValue
                        onCommit()
                    }
                }
            }
            .frame(height: 30)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(formattedValue)
        .accessibilityAdjustableAction { direction in
            let step = (range.upperBound - range.lowerBound) * 0.05
            switch direction {
            case .increment:
                value = min(range.upperBound, value + step)
            case .decrement:
                value = max(range.lowerBound, value - step)
            @unknown default:
                break
            }
            onCommit()
        }
    }
}
