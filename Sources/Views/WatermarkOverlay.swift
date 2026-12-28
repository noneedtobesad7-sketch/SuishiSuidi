import SwiftUI

struct WatermarkOverlay: View {
    let timeText: String
    let locationText: String
    var coordinateText: String = ""
    var onTapTime: (() -> Void)?
    var onTapLocation: (() -> Void)?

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
                        action: onTapTime
                    )

                    if !locationText.isEmpty {
                        watermarkButton(
                            text: locationText,
                            fontSize: geometry.size.width * LayoutMetrics.watermarkLocationFontRatio,
                            weight: .regular,
                            action: onTapLocation
                        )
                    }

                    if !coordinateText.isEmpty {
                        watermarkButton(
                            text: coordinateText,
                            fontSize: geometry.size.width * LayoutMetrics.watermarkCoordinateFontRatio,
                            weight: .regular,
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
        action: (() -> Void)?
    ) -> some View {
        let label = Text(text)
            .font(.system(size: fontSize, weight: weight))
            .lineLimit(1)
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
}
