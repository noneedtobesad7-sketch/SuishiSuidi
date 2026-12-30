import SwiftUI
import UIKit

struct ArcWatermarkOverlay: View {
    let timeText: String
    let locationText: String
    var coordinateText: String = ""
    let center: CGPoint
    let zoomRadius: CGFloat
    var onTapTime: (() -> Void)?
    var onTapLocation: (() -> Void)?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack {
                arcLine(
                    text: timeText,
                    radius: zoomRadius + 78,
                    fontSize: max(13, width * 0.036),
                    weight: .semibold,
                    action: onTapTime
                )
                if !locationText.isEmpty {
                    arcLine(
                        text: locationText,
                        radius: zoomRadius + 56,
                        fontSize: max(11, width * 0.030),
                        weight: .regular,
                        action: onTapLocation
                    )
                }
                if !coordinateText.isEmpty {
                    arcLine(
                        text: coordinateText,
                        radius: zoomRadius + 36,
                        fontSize: max(10, width * 0.026),
                        weight: .regular,
                        action: onTapLocation
                    )
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .allowsHitTesting(true)
    }

    private func arcLine(
        text: String,
        radius: CGFloat,
        fontSize: CGFloat,
        weight: Font.Weight,
        action: (() -> Void)?
    ) -> some View {
        let glyphs = Array(text)
        let font = UIFont.systemFont(ofSize: fontSize, weight: uiWeight(weight))
        let widths = glyphs.map { glyphWidth(String($0), font: font) }
        let total = widths.reduce(0, +)
        let maxSpan = radius * 1.35
        let scale = total > maxSpan && total > 0 ? maxSpan / total : 1
        let fitted = widths.map { $0 * scale }
        let fittedTotal = fitted.reduce(0, +)

        return ZStack {
            ForEach(Array(glyphs.enumerated()), id: \.offset) { index, glyph in
                let prefix = fitted.prefix(index).reduce(0, +)
                let mid = prefix + fitted[index] / 2
                let angle = -.pi / 2 + (mid - fittedTotal / 2) / max(radius, 1)
                let point = CGPoint(
                    x: center.x + cos(angle) * radius,
                    y: center.y + sin(angle) * radius
                )
                Text(String(glyph))
                    .font(.system(size: fontSize * scale, weight: weight))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.7), radius: 1.4, x: 0, y: 1)
                    .rotationEffect(.radians(Double(angle + .pi / 2)))
                    .position(point)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            action?()
        }
    }

    private func glyphWidth(_ text: String, font: UIFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private func uiWeight(_ weight: Font.Weight) -> UIFont.Weight {
        weight == .semibold ? .semibold : .regular
    }
}
