import UIKit
import CoreGraphics

enum ImageComposer {
    static func render(
        image: UIImage,
        timeText: String,
        locationText: String,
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
                locationText: locationText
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
        locationText: String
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
        let locationFont = TextFitter.fitSingleLineFont(
            text: locationText,
            baseSize: width * LayoutMetrics.watermarkLocationFontRatio,
            weight: .regular,
            maxWidth: maxWidth
        )

        let timeAttrs: [NSAttributedString.Key: Any] = [
            .font: timeFont,
            .foregroundColor: UIColor.white
        ]
        let locationAttrs: [NSAttributedString.Key: Any] = [
            .font: locationFont,
            .foregroundColor: UIColor.white
        ]
        let timeHeight = (timeText as NSString).size(withAttributes: timeAttrs).height
        let locationHeight = locationText.isEmpty
            ? 0
            : (locationText as NSString).size(withAttributes: locationAttrs).height
        let totalHeight = timeHeight + (locationText.isEmpty ? 0 : spacing + locationHeight)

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
                in: CGRect(x: padding, y: y, width: maxWidth, height: locationHeight),
                withAttributes: locationAttrs
            )
        }
        context.restoreGState()
    }

    private static func drawAnnotations(
        context: CGContext,
        size: CGSize,
        annotations: [Annotation]
    ) {
        let width = size.width
        let shadowOffset = CGSize(width: 0, height: width * 0.001)
        let shadowBlur = width * 0.002

        context.saveGState()
        context.setShadow(
            offset: shadowOffset,
            blur: shadowBlur,
            color: UIColor.black.withAlphaComponent(0.6).cgColor
        )
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(UIColor.white.cgColor)
        context.setFillColor(UIColor.white.cgColor)

        for annotation in annotations {
            switch annotation.body {
            case .shape(let shape):
                stroke(
                    strokes: shape.strokes,
                    lineWidth: shape.lineWidth * width,
                    context: context,
                    size: size
                )
            case .ink(let ink):
                stroke(
                    strokes: ink.strokes,
                    lineWidth: ink.lineWidth * width,
                    context: context,
                    size: size
                )
            case .text:
                break
            }
        }
        context.restoreGState()

        for annotation in annotations {
            guard case .text(let textBox) = annotation.body else { continue }
            drawText(
                textBox,
                context: context,
                size: size,
                shadowOffset: shadowOffset,
                shadowBlur: shadowBlur
            )
        }
    }

    private static func stroke(
        strokes: [[CGPoint]],
        lineWidth: CGFloat,
        context: CGContext,
        size: CGSize
    ) {
        guard lineWidth > 0 else { return }
        context.setLineWidth(max(1, lineWidth))
        context.beginPath()
        for stroke in strokes where !stroke.isEmpty {
            var iterator = stroke.makeIterator()
            guard let first = iterator.next() else { continue }
            context.move(to: point(first, size: size))
            while let next = iterator.next() {
                context.addLine(to: point(next, size: size))
            }
        }
        context.strokePath()
    }

    private static func drawText(
        _ textBox: TextBoxAnnotation,
        context: CGContext,
        size: CGSize,
        shadowOffset: CGSize,
        shadowBlur: CGFloat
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
            .foregroundColor: UIColor.white,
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
            offset: shadowOffset,
            blur: shadowBlur,
            color: UIColor.black.withAlphaComponent(0.6).cgColor
        )
        attributed.draw(
            with: drawRect,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        context.restoreGState()
    }

    private static func point(_ point: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(x: point.x * size.width, y: point.y * size.height)
    }
}
