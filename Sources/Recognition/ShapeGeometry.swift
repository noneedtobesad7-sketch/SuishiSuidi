import Foundation
import CoreGraphics

enum ShapeGeometry {
    static func strokes(for kind: ShapeKind, in rect: CGRect) -> [[CGPoint]] {
        let unit = normalize(unitStrokes(for: kind))
        return unit.map { stroke in
            stroke.map { point in
                CGPoint(
                    x: rect.minX + clamp01(point.x) * rect.width,
                    y: rect.minY + clamp01(point.y) * rect.height
                )
            }
        }
    }

    private static func clamp01(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }

    private static func unitStrokes(for kind: ShapeKind) -> [[CGPoint]] {
        switch kind {
        case .line:
            return [[CGPoint(x: 0.05, y: 0.95), CGPoint(x: 0.95, y: 0.05)]]
        case .arrow:
            return [
                [CGPoint(x: 0.08, y: 0.92), CGPoint(x: 0.92, y: 0.08)],
                [CGPoint(x: 0.92, y: 0.08), CGPoint(x: 0.62, y: 0.08)],
                [CGPoint(x: 0.92, y: 0.08), CGPoint(x: 0.92, y: 0.38)]
            ]
        case .rectangle:
            return [[
                CGPoint(x: 0, y: 0),
                CGPoint(x: 1, y: 0),
                CGPoint(x: 1, y: 1),
                CGPoint(x: 0, y: 1),
                CGPoint(x: 0, y: 0)
            ]]
        case .ellipse:
            return [closedCircle(center: CGPoint(x: 0.5, y: 0.5), rx: 0.5, ry: 0.5, segments: 64)]
        case .triangle:
            return [[
                CGPoint(x: 0.5, y: 0),
                CGPoint(x: 1, y: 1),
                CGPoint(x: 0, y: 1),
                CGPoint(x: 0.5, y: 0)
            ]]
        case .diamond:
            return [[
                CGPoint(x: 0.5, y: 0),
                CGPoint(x: 1, y: 0.5),
                CGPoint(x: 0.5, y: 1),
                CGPoint(x: 0, y: 0.5),
                CGPoint(x: 0.5, y: 0)
            ]]
        case .pentagon:
            return [regularPolygon(sides: 5)]
        case .hexagon:
            return [regularPolygon(sides: 6)]
        case .star:
            return [star()]
        case .heart:
            return [heart()]
        case .speechBubble:
            return [speechBubble()]
        case .cloud:
            return [cloud()]
        case .check:
            return [[
                CGPoint(x: 0.12, y: 0.56),
                CGPoint(x: 0.38, y: 0.84),
                CGPoint(x: 0.88, y: 0.16)
            ]]
        case .cross:
            return [
                [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)],
                [CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0)]
            ]
        case .plus:
            return [
                [CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)],
                [CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)]
            ]
        case .questionMark:
            return [
                questionMarkMain(),
                closedCircle(center: CGPoint(x: 0.5, y: 0.9), rx: 0.075, ry: 0.075, segments: 24)
            ]
        case .exclamationMark:
            return [
                [CGPoint(x: 0.5, y: 0.08), CGPoint(x: 0.5, y: 0.7)],
                closedCircle(center: CGPoint(x: 0.5, y: 0.9), rx: 0.08, ry: 0.08, segments: 24)
            ]
        case .wavyLine:
            return [wavyLine()]
        }
    }

    private static func normalize(_ strokes: [[CGPoint]]) -> [[CGPoint]] {
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        var found = false

        for stroke in strokes {
            for point in stroke {
                found = true
                minX = min(minX, point.x)
                minY = min(minY, point.y)
                maxX = max(maxX, point.x)
                maxY = max(maxY, point.y)
            }
        }
        guard found else { return strokes }

        let width = maxX - minX
        let height = maxY - minY
        return strokes.map { stroke in
            stroke.map { point in
                CGPoint(
                    x: width > 0.0001 ? (point.x - minX) / width : 0.5,
                    y: height > 0.0001 ? (point.y - minY) / height : 0.5
                )
            }
        }
    }

    private static func closedCircle(
        center: CGPoint,
        rx: CGFloat,
        ry: CGFloat,
        segments: Int
    ) -> [CGPoint] {
        var points: [CGPoint] = []
        for index in 0...segments {
            let angle = CGFloat(index) / CGFloat(segments) * 2 * .pi
            points.append(
                CGPoint(
                    x: center.x + cos(angle) * rx,
                    y: center.y + sin(angle) * ry
                )
            )
        }
        return points
    }

    private static func arcPoints(
        center: CGPoint,
        rx: CGFloat,
        ry: CGFloat,
        startAngle: CGFloat,
        endAngle: CGFloat,
        segments: Int = 12
    ) -> [CGPoint] {
        var points: [CGPoint] = []
        for index in 0...segments {
            let t = CGFloat(index) / CGFloat(segments)
            let angle = startAngle + (endAngle - startAngle) * t
            points.append(
                CGPoint(
                    x: center.x + cos(angle) * rx,
                    y: center.y + sin(angle) * ry
                )
            )
        }
        return points
    }

    private static func upperArc(
        centerX: CGFloat,
        baseY: CGFloat,
        radius: CGFloat,
        segments: Int = 16
    ) -> [CGPoint] {
        var points: [CGPoint] = []
        for index in 0...segments {
            let t = CGFloat(index) / CGFloat(segments)
            let angle = CGFloat.pi * (1 - t)
            points.append(
                CGPoint(
                    x: centerX + cos(angle) * radius,
                    y: baseY - sin(angle) * radius
                )
            )
        }
        return points
    }

    private static func regularPolygon(sides: Int) -> [CGPoint] {
        var points: [CGPoint] = []
        let startAngle = -CGFloat.pi / 2
        for index in 0..<sides {
            let angle = startAngle + CGFloat(index) * 2 * .pi / CGFloat(sides)
            points.append(
                CGPoint(
                    x: 0.5 + cos(angle) * 0.5,
                    y: 0.5 + sin(angle) * 0.5
                )
            )
        }
        points.append(points[0])
        return points
    }

    private static func star() -> [CGPoint] {
        var points: [CGPoint] = []
        for index in 0..<10 {
            let radius: CGFloat = index.isMultiple(of: 2) ? 0.5 : 0.21
            let angle = -CGFloat.pi / 2 + CGFloat(index) * CGFloat.pi / 5
            points.append(
                CGPoint(
                    x: 0.5 + cos(angle) * radius,
                    y: 0.5 + sin(angle) * radius
                )
            )
        }
        points.append(points[0])
        return points
    }

    private static func heart() -> [CGPoint] {
        var points: [CGPoint] = []
        for index in 0...160 {
            let t = CGFloat(index) / 160 * 2 * .pi
            let sine = sin(t)
            let x = 16 * sine * sine * sine
            let y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
            points.append(CGPoint(x: x, y: -y))
        }
        return points
    }

    private static func speechBubble() -> [CGPoint] {
        var points: [CGPoint] = []
        let radius: CGFloat = 0.15
        let left = CGFloat(0.05)
        let right = CGFloat(0.95)
        let top = CGFloat(0.05)
        let bottom = CGFloat(0.75)

        points.append(contentsOf: arcPoints(
            center: CGPoint(x: left + radius, y: top + radius),
            rx: radius,
            ry: radius,
            startAngle: .pi,
            endAngle: 1.5 * .pi
        ))
        points.append(CGPoint(x: right - radius, y: top))
        points.append(contentsOf: arcPoints(
            center: CGPoint(x: right - radius, y: top + radius),
            rx: radius,
            ry: radius,
            startAngle: 1.5 * .pi,
            endAngle: 2 * .pi
        ))
        points.append(CGPoint(x: right, y: bottom - radius))
        points.append(contentsOf: arcPoints(
            center: CGPoint(x: right - radius, y: bottom - radius),
            rx: radius,
            ry: radius,
            startAngle: 0,
            endAngle: .pi / 2
        ))
        points.append(CGPoint(x: 0.36, y: bottom))
        points.append(CGPoint(x: 0.2, y: 0.96))
        points.append(CGPoint(x: 0.26, y: bottom))
        points.append(CGPoint(x: left + radius, y: bottom))
        points.append(contentsOf: arcPoints(
            center: CGPoint(x: left + radius, y: bottom - radius),
            rx: radius,
            ry: radius,
            startAngle: .pi / 2,
            endAngle: .pi
        ))
        points.append(points[0])
        return points
    }

    private static func cloud() -> [CGPoint] {
        var points: [CGPoint] = []
        let baseY = CGFloat(0.72)
        let bumps: [(centerX: CGFloat, radius: CGFloat)] = [
            (0.19, 0.13),
            (0.50, 0.18),
            (0.81, 0.13)
        ]

        points.append(CGPoint(x: 0.06, y: baseY))
        for bump in bumps {
            points.append(contentsOf: upperArc(
                centerX: bump.centerX,
                baseY: baseY,
                radius: bump.radius
            ))
        }
        points.append(CGPoint(x: 0.94, y: 0.82))
        points.append(CGPoint(x: 0.06, y: 0.82))
        points.append(CGPoint(x: 0.06, y: baseY))
        return points
    }

    private static func questionMarkMain() -> [CGPoint] {
        let first = cubicBezier(
            p0: CGPoint(x: 0.28, y: 0.3),
            p1: CGPoint(x: 0.28, y: 0.04),
            p2: CGPoint(x: 0.72, y: 0.04),
            p3: CGPoint(x: 0.72, y: 0.3),
            steps: 24
        )
        let second = cubicBezier(
            p0: CGPoint(x: 0.72, y: 0.3),
            p1: CGPoint(x: 0.72, y: 0.43),
            p2: CGPoint(x: 0.5, y: 0.46),
            p3: CGPoint(x: 0.5, y: 0.64),
            steps: 18
        )
        var points = first
        points.append(contentsOf: second.dropFirst())
        points.append(CGPoint(x: 0.5, y: 0.72))
        return points
    }

    private static func cubicBezier(
        p0: CGPoint,
        p1: CGPoint,
        p2: CGPoint,
        p3: CGPoint,
        steps: Int
    ) -> [CGPoint] {
        var points: [CGPoint] = []
        for index in 0...steps {
            let t = CGFloat(index) / CGFloat(steps)
            let oneMinusT = 1 - t
            let x = oneMinusT * oneMinusT * oneMinusT * p0.x
                + 3 * oneMinusT * oneMinusT * t * p1.x
                + 3 * oneMinusT * t * t * p2.x
                + t * t * t * p3.x
            let y = oneMinusT * oneMinusT * oneMinusT * p0.y
                + 3 * oneMinusT * oneMinusT * t * p1.y
                + 3 * oneMinusT * t * t * p2.y
                + t * t * t * p3.y
            points.append(CGPoint(x: x, y: y))
        }
        return points
    }

    private static func wavyLine() -> [CGPoint] {
        var points: [CGPoint] = []
        for index in 0...80 {
            let x = CGFloat(index) / 80
            let y = 0.5 + 0.25 * sin(x * 2 * .pi * 2)
            points.append(CGPoint(x: x, y: y))
        }
        return points
    }
}
