import UIKit
import XCTest

final class CameraSnapshotTests: XCTestCase {
    func testCameraScreenSnapshotHasOrbAndNoShaderPlaceholder() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiSnapshot"]
        app.launch()

        let background = app.otherElements["snapshot-camera-background"]
        XCTAssertTrue(background.waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["snapshot-orb"].waitForExistence(timeout: 4), "Orb is missing from the camera screen")
        XCTAssertTrue(app.descendants(matching: .any)["snapshot-watermark"].waitForExistence(timeout: 4), "Curved watermark is missing from the camera screen")

        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "camera-screen"
        attachment.lifetime = .keepAlways
        add(attachment)

        guard let image = UIImage(data: screenshot.pngRepresentation),
              let cgImage = image.cgImage else {
            XCTFail("Unable to read camera screenshot")
            return
        }

        let stats = pixelStats(cgImage)
        XCTAssertLessThan(stats.placeholderRatio, 0.01, "Shader failure placeholder is visible")
        XCTAssertGreaterThan(stats.warmRatio, 0.15, "Camera background is missing")
        XCTAssertGreaterThan(stats.orbContrast, 8, "Orb area is missing from the camera screen")

        let png = screenshot.pngRepresentation
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("camera-screen.png")
        try png.write(to: temporary)
        if let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !directory.isEmpty {
            let output = URL(fileURLWithPath: directory).appendingPathComponent("camera-screen.png")
            try? FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? png.write(to: output)
        }
    }

    private func pixelStats(_ image: CGImage) -> (placeholderRatio: Double, warmRatio: Double, orbContrast: Double) {
        let width = image.width
        let height = image.height
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (1, 0, 0)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var placeholder = 0
        var warm = 0
        var orbLuma = 0
        var orbCount = 0
        var aroundLuma = 0
        var aroundCount = 0
        let orbCenterX = width / 2
        let orbCenterY = height - Int(Double(height) * 0.12)
        let orbRadius = max(28, width / 12)

        for y in 0..<height {
            for x in 0..<width {
                let i = y * bytesPerRow + x * bytesPerPixel
                let r = Int(pixels[i])
                let g = Int(pixels[i + 1])
                let b = Int(pixels[i + 2])
                if r > 220 && g > 200 && b < 80 { placeholder += 1 }
                if r > 180 && g < 80 && b < 80 { placeholder += 1 }
                if r > 120 && g > 60 && b < 120 { warm += 1 }

                let dx = x - orbCenterX
                let dy = y - orbCenterY
                let luma = r + g + b
                if dx * dx + dy * dy < orbRadius * orbRadius {
                    orbLuma += luma
                    orbCount += 1
                } else if dy > -orbRadius * 2 && dy < orbRadius * 2 && abs(dx) < orbRadius * 2 {
                    aroundLuma += luma
                    aroundCount += 1
                }
            }
        }

        let total = Double(width * height)
        let orbAverage = orbCount == 0 ? 0 : Double(orbLuma) / Double(orbCount)
        let aroundAverage = aroundCount == 0 ? 0 : Double(aroundLuma) / Double(aroundCount)
        return (
            Double(placeholder) / total,
            Double(warm) / total,
            abs(orbAverage - aroundAverage)
        )
    }
}
