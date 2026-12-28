import SwiftUI
import UIKit

enum BrushStroke {
    static func draw(
        strokes: [[CGPoint]],
        lineWidth: CGFloat,
        color: Color,
        in context: inout GraphicsContext,
        size: CGSize
    ) {
        let width = max(1.6, lineWidth * size.width)
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.38), radius: 1.1, x: 0, y: 0.6))
            for stroke in strokes where stroke.count >= 2 {
                layer.stroke(
                    smoothPath(stroke, size: size),
                    with: .color(color),
                    style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
                )
            }
        }
    }

    static func drawUIKit(
        strokes: [[CGPoint]],
        lineWidth: CGFloat,
        color: UIColor,
        context: CGContext,
        size: CGSize
    ) {
        let width = max(1.6, lineWidth * size.width)
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: 0.6),
            blur: 1.4,
            color: UIColor.black.withAlphaComponent(0.38).cgColor
        )
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        for stroke in strokes where stroke.count >= 2 {
            context.addPath(smoothCGPath(stroke, size: size))
            context.strokePath()
        }
        context.restoreGState()
    }

    static func smoothPath(_ stroke: [CGPoint], size: CGSize) -> Path {
        var path = Path()
        let points = stroke.map { denormalize($0, size: size) }
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 1 else { return path }
        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }

        for index in 0..<(points.count - 1) {
            let p0 = points[max(index - 1, 0)]
            let p1 = points[index]
            let p2 = points[index + 1]
            let p3 = points[min(index + 2, points.count - 1)]
            let control1 = CGPoint(
                x: p1.x + (p2.x - p0.x) / 6,
                y: p1.y + (p2.y - p0.y) / 6
            )
            let control2 = CGPoint(
                x: p2.x - (p3.x - p1.x) / 6,
                y: p2.y - (p3.y - p1.y) / 6
            )
            path.addCurve(to: p2, control1: control1, control2: control2)
        }
        return path
    }

    private static func smoothCGPath(_ stroke: [CGPoint], size: CGSize) -> CGPath {
        let path = CGMutablePath()
        let points = stroke.map { denormalize($0, size: size) }
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 1 else { return path }
        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }

        for index in 0..<(points.count - 1) {
            let p0 = points[max(index - 1, 0)]
            let p1 = points[index]
            let p2 = points[index + 1]
            let p3 = points[min(index + 2, points.count - 1)]
            let control1 = CGPoint(
                x: p1.x + (p2.x - p0.x) / 6,
                y: p1.y + (p2.y - p0.y) / 6
            )
            let control2 = CGPoint(
                x: p2.x - (p3.x - p1.x) / 6,
                y: p2.y - (p3.y - p1.y) / 6
            )
            path.addCurve(to: p2, control1: control1, control2: control2)
        }
        return path
    }

    private static func denormalize(_ point: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(x: point.x * size.width, y: point.y * size.height)
    }
}
