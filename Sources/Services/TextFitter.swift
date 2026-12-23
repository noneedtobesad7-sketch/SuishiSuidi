import UIKit

enum TextFitter {
    static func fitMultiLineFontSize(
        text: String,
        boxSize: CGSize,
        imageWidth: CGFloat
    ) -> CGFloat {
        guard !text.isEmpty, boxSize.width > 0, boxSize.height > 0 else {
            return max(1, imageWidth * 0.006)
        }

        let padding = imageWidth * LayoutMetrics.textBoxPaddingRatio
        let available = CGSize(
            width: max(1, boxSize.width - padding * 2),
            height: max(1, boxSize.height - padding * 2)
        )
        let minSize = max(1, imageWidth * 0.004)
        let maxSize = max(minSize, min(available.height, imageWidth * 0.12))

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping

        func fits(_ size: CGFloat) -> Bool {
            let font = UIFont.systemFont(ofSize: size)
            let attributed = NSAttributedString(
                string: text,
                attributes: [.font: font, .paragraphStyle: style]
            )
            let rect = attributed.boundingRect(
                with: available,
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            )
            return rect.width <= available.width + 0.5
                && rect.height <= available.height + 0.5
        }

        if fits(maxSize) {
            return maxSize
        }
        if !fits(minSize) {
            return minSize
        }

        var low = minSize
        var high = maxSize
        for _ in 0..<18 {
            let mid = (low + high) / 2
            if fits(mid) {
                low = mid
            } else {
                high = mid
            }
        }
        return low
    }

    static func fitSingleLineFont(
        text: String,
        baseSize: CGFloat,
        weight: UIFont.Weight,
        maxWidth: CGFloat
    ) -> UIFont {
        let minimumSize = max(1, baseSize * 0.5)
        var size = max(baseSize, minimumSize)
        while size > minimumSize {
            let font = UIFont.systemFont(ofSize: size, weight: weight)
            let width = (text as NSString).size(withAttributes: [.font: font]).width
            if width <= maxWidth {
                return font
            }
            size *= 0.94
        }
        return UIFont.systemFont(ofSize: minimumSize, weight: weight)
    }
}
