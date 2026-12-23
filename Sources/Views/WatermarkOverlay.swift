import SwiftUI

struct WatermarkOverlay: View {
    let timeText: String
    let locationText: String

    var body: some View {
        GeometryReader { geometry in
            VStack(
                alignment: .leading,
                spacing: geometry.size.width * LayoutMetrics.watermarkSpacingRatio
            ) {
                Text(timeText)
                    .font(
                        .system(
                            size: geometry.size.width * LayoutMetrics.watermarkTimeFontRatio,
                            weight: .semibold
                        )
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)

                if !locationText.isEmpty {
                    Text(locationText)
                        .font(
                            .system(
                                size: geometry.size.width * LayoutMetrics.watermarkLocationFontRatio
                            )
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.7), radius: 1.5, x: 0, y: 1)
            .padding(geometry.size.width * LayoutMetrics.watermarkPaddingRatio)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .allowsHitTesting(false)
    }
}
