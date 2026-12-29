import SwiftUI

struct WatermarkOverlay: View {
    let timeText: String
    let locationText: String
    var coordinateText: String = ""
    var showsPreciseLocationHint: Bool = false
    var onTapTime: (() -> Void)?
    var onTapLocation: (() -> Void)?
    var onTapPreciseLocationHint: (() -> Void)?

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .allowsHitTesting(false)

                VStack(
                    alignment: .leading,
                    spacing: geometry.size.width * LayoutMetrics.watermarkSpacingRatio
                ) {
                    watermarkButton(
                        text: timeText,
                        fontSize: geometry.size.width * LayoutMetrics.watermarkTimeFontRatio,
                        weight: .semibold,
                        lineLimit: 1,
                        action: onTapTime
                    )

                    if !locationText.isEmpty {
                        watermarkButton(
                            text: locationText,
                            fontSize: geometry.size.width * LayoutMetrics.watermarkLocationFontRatio,
                            weight: .regular,
                            lineLimit: 3,
                            action: onTapLocation
                        )
                    }

                    if showsPreciseLocationHint {
                        preciseLocationHint(
                            fontSize: geometry.size.width * LayoutMetrics.watermarkCoordinateFontRatio
                        )
                    }

                    if !coordinateText.isEmpty {
                        watermarkButton(
                            text: coordinateText,
                            fontSize: geometry.size.width * LayoutMetrics.watermarkCoordinateFontRatio,
                            weight: .regular,
                            lineLimit: 1,
                            action: onTapLocation
                        )
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.7), radius: 1.5, x: 0, y: 1)
                .padding(geometry.size.width * LayoutMetrics.watermarkPaddingRatio)
            }
        }
    }

    @ViewBuilder
    private func watermarkButton(
        text: String,
        fontSize: CGFloat,
        weight: Font.Weight,
        lineLimit: Int,
        action: (() -> Void)?
    ) -> some View {
        let label = Text(text)
            .font(.system(size: fontSize, weight: weight))
            .lineLimit(lineLimit)
            .minimumScaleFactor(0.5)
            .padding(.vertical, 2)
            .contentShape(Rectangle())

        if let action {
            Button(action: action) {
                label
            }
            .buttonStyle(.plain)
        } else {
            label
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func preciseLocationHint(fontSize: CGFloat) -> some View {
        let label = Text("精确位置未开启")
            .font(.system(size: max(10, fontSize * 0.82), weight: .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.42), in: Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(0.28), lineWidth: 0.6)
            )
            .contentShape(Capsule())

        if let onTapPreciseLocationHint {
            Button(action: onTapPreciseLocationHint) {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel("精确位置未开启")
            .accessibilityHint("临时开启精确位置，或前往设置")
        } else {
            label
                .allowsHitTesting(false)
        }
    }
}
