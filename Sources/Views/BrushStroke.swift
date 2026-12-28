import SwiftUI
import UIKit

enum BrushStroke {
    static func draw(
        strokes: [[CGPoint]],
        lineWidth: CGFloat,
        color: Color,
        in context: inout GraphicsContext,
        size: CGSize,
        paintStyle: Bool
    ) {
        let width = max(2.4, lineWidth * size.width)
        for stroke in strokes where stroke.count >= 2 {
            if paintStyle {
                drawPaintStroke(
                    stroke,
                    baseWidth: width,
                    color: color,
                    in: &context,
                    size: size
                )
            } else {
                var path = Path()
                path.move(to: denormalize(stroke[0], size: size))
                for point in stroke.dropFirst() {
                    path.addLine(to: denormalize(point, size: size))
                }
                context.stroke(
                    path,
                    with: .color(color.opacity(0.28)),
                    style: StrokeStyle(
                        lineWidth: width * 1.55,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                context.stroke(
                    path,
                    with: .color(color),
                    style: StrokeStyle(
                        lineWidth: width,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
            }
        }
    }

    static func drawUIKit(
        strokes: [[CGPoint]],
        lineWidth: CGFloat,
        color: UIColor,
        context: CGContext,
        size: CGSize,
        paintStyle: Bool
    ) {
        let width = max(2.4, lineWidth * size.width)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        for stroke in strokes where stroke.count >= 2 {
            if paintStyle {
                drawPaintStrokeUIKit(
                    stroke,
                    baseWidth: width,
                    color: color,
                    context: context,
                    size: size
                )
            } else {
                context.setStrokeColor(color.withAlphaComponent(0.28).cgColor)
                context.setLineWidth(width * 1.55)
                strokePath(stroke, context: context, size: size)
                context.setStrokeColor(color.cgColor)
                context.setLineWidth(width)
                strokePath(stroke, context: context, size: size)
            }
        }
    }

    private static func drawPaintStroke(
        _ stroke: [CGPoint],
        baseWidth: CGFloat,
        color: Color,
        in context: inout GraphicsContext,
        size: CGSize
    ) {
        for index in 1..<stroke.count {
            let start = denormalize(stroke[index - 1], size: size)
            let end = denormalize(stroke[index], size: size)
            let segment = hypot(end.x - start.x, end.y - start.y)
            let pressure = max(0.72, min(1.18, 1.12 - segment / 48))
            var path = Path()
            path.move(to: start)
            path.addLine(to: end)
            context.stroke(
                path,
                with: .color(color.opacity(0.22)),
                style: StrokeStyle(
                    lineWidth: baseWidth * pressure * 1.7,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            context.stroke(
                path,
                with: .color(color.opacity(0.94)),
                style: StrokeStyle(
                    lineWidth: baseWidth * pressure,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
    }

    private static func drawPaintStrokeUIKit(
        _ stroke: [CGPoint],
        baseWidth: CGFloat,
        color: UIColor,
        context: CGContext,
        size: CGSize
    ) {
        for index in 1..<stroke.count {
            let start = denormalize(stroke[index - 1], size: size)
            let end = denormalize(stroke[index], size: size)
            let segment = hypot(end.x - start.x, end.y - start.y)
            let pressure = max(0.72, min(1.18, 1.12 - segment / 48))
            context.setStrokeColor(color.withAlphaComponent(0.22).cgColor)
            context.setLineWidth(baseWidth * pressure * 1.7)
            context.beginPath()
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
            context.setStrokeColor(color.withAlphaComponent(0.94).cgColor)
            context.setLineWidth(baseWidth * pressure)
            context.beginPath()
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
        }
    }

    private static func strokePath(
        _ stroke: [CGPoint],
        context: CGContext,
        size: CGSize
    ) {
        context.beginPath()
        context.move(to: denormalize(stroke[0], size: size))
        for point in stroke.dropFirst() {
            context.addLine(to: denormalize(point, size: size))
        }
        context.strokePath()
    }

    private static func denormalize(_ point: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(x: point.x * size.width, y: point.y * size.height)
    }
}
