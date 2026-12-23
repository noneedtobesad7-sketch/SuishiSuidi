import UIKit
import CoreGraphics

enum ImageUtilities {
    static func normalized(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up && image.scale == 1 {
            return image
        }

        let targetSize = CGSize(
            width: image.size.width * image.scale,
            height: image.size.height * image.scale
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
