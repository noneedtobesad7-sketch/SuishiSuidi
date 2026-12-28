import UIKit
import CoreGraphics

enum ImageComposer {
    static func render(
        image: UIImage,
        timeText: String,
        locationText: String,
        coordinateText: String = "",
        annotations: [Annotation]
    ) -> UIImage {
        let base = ImageUtilities.normalized(image)
        let size = base.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            base.draw(in: CGRect(origin: .zero, size: size))
            drawWatermark(
                context: context.cgContext,
                size: size,
                timeText: timeText,
                locationText: locationText,
                coordinateText: coordinateText
            )
            drawAnnotations(
                context: context.cgContext,
                size: size,
                annotations: annotations
            )
        }
    }

    private static func drawWatermark(
        context: CGContext,
        size: CGSize,
        timeText: String,
        locationText: String,
        coordinateText: String
    ) {
        let width = size.width
        let padding = width * LayoutMetrics.watermarkPaddingRatio
        let maxWidth = max(1, width - padding * 2)
        let spacing = width * LayoutMetrics.watermarkSpacingRatio
        let timeFont = TextFitter.fitSingleLineFont(
            text: timeText,
            baseSize: width * LayoutMetrics.watermarkTimeFontRatio,
            weight: .semibold,
            maxWidth: maxWidth
        )
        let locationFont = UIFont.systemFont(
            ofSize: width * LayoutMetrics.watermarkLocationFontRatio,
            weight: .regular
        )
        let coordinateFont = TextFitter.fitSingleLineFont(
            text: coordinateText,
            baseSize: width * LayoutMetrics.watermarkCoordinateFontRatio,
            weight: .regular,
            maxWidth: maxWidth
        )

        let timeAttrs: [NSAttributedString.Key: Any] = [
            .font: timeFont,
            .foregroundColor: UIColor.white
        ]
        let locationStyle = NSMutableParagraphStyle()
        locationStyle.lineBreakMode = .byWordWrapping
        let locationAttrs: [NSAttributedString.Key: Any] = [
            .font: locationFont,
            .foregroundColor: UIColor.white,
            .paragraphStyle: locationStyle
        ]
        let coordinateAttrs: [NSAttributedString.Key: Any] = [
            .font: coordinateFont,
            .foregroundColor: UIColor.white
        ]
        let timeHeight = (timeText as NSString).size(withAttributes: timeAttrs).height
        let locationHeight: CGFloat
        if locationText.isEmpty {
            locationHeight = 0
        } else {
            locationHeight = (locationText as NSString).boundingRect(
                with: CGSize(width: maxWidth, height: width * 0.18),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: locationAttrs,
                context: nil
            ).height
        }
        let coordinateHeight = coordinateText.isEmpty
            ? 0
            : (coordinateText as NSString).size(withAttributes: coordinateAttrs).height
        var totalHeight = timeHeight
        if !locationText.isEmpty {
            totalHeight += spacing + locationHeight
        }
        if !coordinateText.isEmpty {
            totalHeight += spacing + coordinateHeight
        }

        var y = size.height - padding - totalHeight
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: width * 0.001),
            blur: width * 0.002,
            color: UIColor.black.withAlphaComponent(0.7).cgColor
        )

        (timeText as NSString).draw(
            in: CGRect(x: padding, y: y, width: maxWidth, height: timeHeight),
            withAttributes: timeAttrs
        )
        y += timeHeight
        if !locationText.isEmpty {
            y += spacing
            (locationText as NSString).draw(
                with: CGRect(x: padding, y: y, width: maxWidth, height: locationHeight),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: locationAttrs,
                context: nil
            )
            y += locationHeight
        }
        if !coordinateText.isEmpty {
            y += spacing
            (coordinateText as NSString).draw(
                in: CGRect(x: padding, y: y, width: maxWidth, height: coordinateHeight),
                withAttributes: coordinateAttrs
            )
        }
        context.restoreGState()
    }

    private static func drawAnnotations(
        context: CGContext,
        size: CGSize,
        annotations: [Annotation]
    ) {
        context.setLineCap(.round)
        context.setLineJoin(.round)

        for annotation in annotations {
            switch annotation.body {
            case .shape(let shape):
                BrushStroke.drawUIKit(
                    strokes: shape.strokes,
                    lineWidth: shape.lineWidth,
                    color: shape.color.uiColor,
                    context: context,
                    size: size
                )
            case .ink(let ink):
                BrushStroke.drawUIKit(
                    strokes: ink.strokes,
                    lineWidth: ink.lineWidth,
                    color: ink.color.uiColor,
                    context: context,
                    size: size
                )
            case .text:
                break
            }
        }

        for annotation in annotations {
            guard case .text(let textBox) = annotation.body else { continue }
            drawText(
                textBox,
                context: context,
                size: size
            )
        }
    }

    private static func drawText(
        _ textBox: TextBoxAnnotation,
        context: CGContext,
        size: CGSize
    ) {
        guard !textBox.text.isEmpty else { return }
        let rect = CGRect(
            x: textBox.rect.minX * size.width,
            y: textBox.rect.minY * size.height,
            width: textBox.rect.width * size.width,
            height: textBox.rect.height * size.height
        )
        let font = UIFont.systemFont(ofSize: textBox.fontSize * size.width)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textBox.color.uiColor,
            .paragraphStyle: style
        ]
        let attributed = NSAttributedString(string: textBox.text, attributes: attributes)
        let measured = attributed.boundingRect(
            with: CGSize(width: rect.width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        let drawRect = CGRect(
            x: rect.minX,
            y: rect.midY - measured.height / 2,
            width: rect.width,
            height: measured.height
        )

        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: size.width * 0.001),
            blur: size.width * 0.002,
            color: UIColor.black.withAlphaComponent(0.45).cgColor
        )
        attributed.draw(
            with: drawRect,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        context.restoreGState()
    }
}
