import Foundation
import CoreGraphics

struct ShapeRecognitionResult {
    let kind: ShapeKind
    let strokes: [[CGPoint]]
}

enum ShapeRecognizer {
    private static let pointCount = 32
    private static let maxCloudDistance: CGFloat = 0.085

    private static let closedTemplateKinds: [ShapeKind] = [
        .rectangle,
        .ellipse,
        .triangle,
        .diamond,
        .pentagon,
        .hexagon,
        .star,
        .heart,
        .speechBubble,
        .cloud
    ]

    private static let openTemplateKinds: [ShapeKind] = [
        .check,
        .wavyLine
    ]

    private struct CloudTemplate {
        let kind: ShapeKind
        let points: [CGPoint]
    }

    private static let closedTemplates = makeTemplates(closedTemplateKinds)
    private static let openTemplates = makeTemplates(openTemplateKinds)

    static func recognize(_ input: [[CGPoint]]) -> ShapeRecognitionResult? {
        let strokes = input
            .map { stroke in stroke.map { clamp($0) } }
            .filter { $0.count >= 2 }
        guard !strokes.isEmpty else { return nil }

        let overall = boundingRect(of: strokes)
        let scale = max(overall.width, overall.height)
        guard scale > 0.02 else { return nil }

        let dots = strokes.filter { isDot($0, scale: scale) }
        let nonDots = strokes.filter { !isDot($0, scale: scale) }

        if dots.count == 1, nonDots.count == 1,
           let symbol = recognizeDotSymbol(
               main: nonDots[0],
               dot: dots[0],
               overall: overall
           ) {
            return symbol
        }
        guard dots.isEmpty else { return nil }

        if nonDots.count >= 2 {
            if let arrow = recognizeArrow(strokes: nonDots) {
                return arrow
            }
            if let plusCross = recognizePlusCross(strokes: nonDots, overall: overall) {
                return plusCross
            }
        }

        if nonDots.count == 1 {
            let stroke = nonDots[0]
            if let arrow = recognizeSingleStrokeArrow(stroke) {
                return arrow
            }
            if let line = recognizeLine(stroke) {
                return line
            }
            let ownRect = boundingRect(of: [stroke])
            if let closed = recognizeClosed(stroke: stroke, rect: ownRect) {
                return closed
            }
            if let open = recognizeOpen(stroke: stroke, rect: ownRect) {
                return open
            }
        }

        return nil
    }

    static func recognizeMerging(
        previous: Annotation,
        newStrokes: [[CGPoint]]
    ) -> ShapeRecognitionResult? {
        guard let previousStrokes = previous.inkStrokes else { return nil }
        return recognize(previousStrokes + newStrokes)
    }

    private static func result(_ kind: ShapeKind, in rect: CGRect) -> ShapeRecognitionResult {
        ShapeRecognitionResult(
            kind: kind,
            strokes: ShapeGeometry.strokes(for: kind, in: rect)
        )
    }

    private static func recognizeDotSymbol(
        main: [CGPoint],
        dot: [CGPoint],
        overall: CGRect
    ) -> ShapeRecognitionResult? {
        guard let first = main.first, let last = main.last else { return nil }
        let mainRect = boundingRect(of: [main])

        let scale = max(overall.width, overall.height)
        guard minimumDistance(between: main, and: dot) > scale * 0.02 else {
            return nil
        }

        let length = pathLength(main)
        guard length > 0.01 else { return nil }
        let straightness = distance(first, last) / length

        guard mainRect.height > mainRect.width * 0.65 else { return nil }

        if straightness > 0.86 && mainRect.height > mainRect.width * 1.25 {
            return result(.exclamationMark, in: overall)
        }
        return result(.questionMark, in: overall)
    }

    private static func recognizeArrow(strokes: [[CGPoint]]) -> ShapeRecognitionResult? {
        guard strokes.count >= 2, strokes.count <= 4 else { return nil }
        guard let shaftIndex = strokes.indices.max(by: { lhs, rhs in
            pathLength(strokes[lhs]) < pathLength(strokes[rhs])
        }) else {
            return nil
        }

        let shaft = strokes[shaftIndex]
        guard let start = shaft.first, let end = shaft.last else { return nil }
        let chord = distance(start, end)
        let shaftLength = pathLength(shaft)
        guard chord > 0.06, shaftLength > 0, chord / shaftLength > 0.72 else {
            return nil
        }

        let wings = strokes.enumerated()
            .filter { $0.offset != shaftIndex }
            .map(\.element)
        guard !wings.isEmpty else { return nil }

        let startScore = arrowHeadScore(wings: wings, tip: start, tail: end, shaftChord: chord)
        let endScore = arrowHeadScore(wings: wings, tip: end, tail: start, shaftChord: chord)

        let tip: CGPoint
        let tail: CGPoint
        if startScore > 0.55 && startScore >= endScore + 0.12 {
            tip = start
            tail = end
        } else if endScore > 0.55 && endScore >= startScore + 0.12 {
            tip = end
            tail = start
        } else {
            return nil
        }

        return makeArrow(tail: tail, tip: tip, wingPoints: wings.flatMap { $0 })
    }

    private static func arrowHeadScore(
        wings: [[CGPoint]],
        tip: CGPoint,
        tail: CGPoint,
        shaftChord: CGFloat
    ) -> CGFloat {
        let attachRadius = max(0.045, shaftChord * 0.28)
        var attached = 0
        var awayFromTail = 0

        for wing in wings {
            guard let first = wing.first, let last = wing.last else { continue }
            let nearTip = min(distance(first, tip), distance(last, tip))
            let nearTail = min(distance(first, tail), distance(last, tail))
            if nearTip <= attachRadius && nearTip + 0.01 < nearTail {
                attached += 1
            }
            let centroid = centroid(of: wing)
            if distance(centroid, tip) < distance(centroid, tail) {
                awayFromTail += 1
            }
        }

        guard attached > 0 else { return 0 }
        let attachRatio = CGFloat(attached) / CGFloat(wings.count)
        let sideRatio = CGFloat(awayFromTail) / CGFloat(wings.count)
        return attachRatio * 0.7 + sideRatio * 0.3
    }

    private static func recognizeSingleStrokeArrow(_ stroke: [CGPoint]) -> ShapeRecognitionResult? {
        let sampled = resample(stroke, count: 36)
        guard sampled.count >= 12 else { return nil }
        let length = pathLength(sampled)
        guard length > 0.12 else { return nil }

        let headingChanges = headingChangeIndices(sampled, minAngle: .pi / 5)
        guard headingChanges.count >= 1 else { return nil }

        // A one-stroke arrow usually runs along the shaft, then turns back for a wing.
        let candidateTips = [sampled.count - 1] + headingChanges
        for tipIndex in candidateTips {
            guard tipIndex > 6, tipIndex < sampled.count - 2 else { continue }
            let shaft = Array(sampled[0...tipIndex])
            let head = Array(sampled[tipIndex...])
            guard pathLength(shaft) > length * 0.45 else { continue }
            guard straightness(shaft) > 0.78 else { continue }
            guard pathLength(head) > length * 0.12 else { continue }
            guard pathLength(head) < pathLength(shaft) * 0.85 else { continue }

            let tip = sampled[tipIndex]
            let tail = sampled[0]
            let back = normalizedVector(from: tip, to: tail)
            let headVector = normalizedVector(from: tip, to: sampled[sampled.count - 1])
            let alignment = back.x * headVector.x + back.y * headVector.y
            guard alignment > 0.15 else { continue }

            return makeArrow(tail: tail, tip: tip, wingPoints: head)
        }
        return nil
    }

    private static func makeArrow(
        tail: CGPoint,
        tip: CGPoint,
        wingPoints: [CGPoint]
    ) -> ShapeRecognitionResult {
        let length = max(distance(tail, tip), 0.04)
        let headRadius = wingPoints.map { distance($0, tip) }.max() ?? (length * 0.2)
        let headLength = max(length * 0.08, min(headRadius, length * 0.38))
        let back = normalizedVector(from: tip, to: tail)
        let left = rotate(back, by: .pi / 6)
        let right = rotate(back, by: -.pi / 6)
        let wing1 = add(tip, left, scale: headLength)
        let wing2 = add(tip, right, scale: headLength)

        let clean = [
            [tail, tip],
            [tip, wing1],
            [tip, wing2]
        ].map { stroke in
            stroke.map { clamp($0) }
        }

        return ShapeRecognitionResult(kind: .arrow, strokes: clean)
    }

    private static func recognizePlusCross(
        strokes: [[CGPoint]],
        overall: CGRect
    ) -> ShapeRecognitionResult? {
        guard strokes.count == 2 else { return nil }
        let first = strokes[0]
        let second = strokes[1]
        guard let a1 = first.first, let b1 = first.last,
              let a2 = second.first, let b2 = second.last else {
            return nil
        }

        guard straightness(first) > 0.78, straightness(second) > 0.78 else {
            return nil
        }
        guard let intersection = segmentIntersection(a1, b1, a2, b2),
              intersection.t > 0.08, intersection.t < 0.92,
              intersection.u > 0.08, intersection.u < 0.92 else {
            return nil
        }

        let angle1 = lineAngle(a1, b1)
        let angle2 = lineAngle(a2, b2)
        let difference = abs(angle1 - angle2)
        let acuteAngle = min(difference, .pi - difference)
        guard acuteAngle > .pi / 5 else { return nil }

        let plus = distanceToAxis(angle1) < .pi / 8 && distanceToAxis(angle2) < .pi / 8
        return result(plus ? .plus : .cross, in: overall)
    }

    private static func recognizeLine(_ stroke: [CGPoint]) -> ShapeRecognitionResult? {
        guard let first = stroke.first, let last = stroke.last else { return nil }
        let length = pathLength(stroke)
        guard length > 0.02 else { return nil }
        let chord = distance(first, last)
        guard chord > 0.02, chord / length > 0.88 else { return nil }
        return ShapeRecognitionResult(kind: .line, strokes: [[first, last]])
    }

    private static func recognizeClosed(
        stroke: [CGPoint],
        rect: CGRect
    ) -> ShapeRecognitionResult? {
        guard isClosed(stroke, rect: rect) else { return nil }
        let cloud = normalizedCloud([stroke])
        guard !cloud.isEmpty, let kind = bestMatch(cloud, templates: closedTemplates) else {
            return nil
        }
        return result(kind, in: rect)
    }

    private static func recognizeOpen(
        stroke: [CGPoint],
        rect: CGRect
    ) -> ShapeRecognitionResult? {
        guard !isClosed(stroke, rect: rect) else { return nil }
        let cloud = normalizedCloud([stroke])
        guard !cloud.isEmpty, let kind = bestMatch(cloud, templates: openTemplates) else {
            return nil
        }
        return result(kind, in: rect)
    }

    private static func makeTemplates(_ kinds: [ShapeKind]) -> [CloudTemplate] {
        kinds.compactMap { kind in
            let points = normalizedCloud(
                ShapeGeometry.strokes(
                    for: kind,
                    in: CGRect(x: 0, y: 0, width: 1, height: 1)
                )
            )
            return points.isEmpty ? nil : CloudTemplate(kind: kind, points: points)
        }
    }

    private static func bestMatch(
        _ cloud: [CGPoint],
        templates: [CloudTemplate]
    ) -> ShapeKind? {
        var best: (kind: ShapeKind, distance: CGFloat)?
        var secondDistance = CGFloat.greatestFiniteMagnitude

        for template in templates {
            let candidateDistance = cloudDistance(cloud, template.points)
            if let current = best {
                if candidateDistance < current.distance {
                    secondDistance = current.distance
                    best = (template.kind, candidateDistance)
                } else if candidateDistance < secondDistance {
                    secondDistance = candidateDistance
                }
            } else {
                best = (template.kind, candidateDistance)
            }
        }

        guard let best, best.distance < maxCloudDistance else { return nil }
        if secondDistance.isFinite && secondDistance < best.distance * 1.12 + 0.004 {
            return nil
        }
        return best.kind
    }

    private static func normalizedCloud(_ strokes: [[CGPoint]]) -> [CGPoint] {
        var points: [CGPoint] = []
        for stroke in strokes {
            points.append(contentsOf: resample(stroke, count: pointCount))
        }
        guard !points.isEmpty else { return [] }

        let rect = boundingRect(of: [points])
        guard rect.width > 0.0001 || rect.height > 0.0001 else { return [] }
        let width = max(rect.width, 0.0001)
        let height = max(rect.height, 0.0001)
        return points.map { point in
            CGPoint(
                x: (point.x - rect.minX) / width,
                y: (point.y - rect.minY) / height
            )
        }
    }

    private static func cloudDistance(_ first: [CGPoint], _ second: [CGPoint]) -> CGFloat {
        guard !first.isEmpty, !second.isEmpty else {
            return .greatestFiniteMagnitude
        }
        var total: CGFloat = 0
        for point in first {
            total += nearestDistance(point, in: second)
        }
        for point in second {
            total += nearestDistance(point, in: first)
        }
        return total / CGFloat(first.count + second.count)
    }

    private static func nearestDistance(_ point: CGPoint, in cloud: [CGPoint]) -> CGFloat {
        var best = CGFloat.greatestFiniteMagnitude
        for candidate in cloud {
            let candidateDistance = distance(point, candidate)
            if candidateDistance < best {
                best = candidateDistance
            }
        }
        return best
    }

    private static func minimumDistance(
        between first: [CGPoint],
        and second: [CGPoint]
    ) -> CGFloat {
        guard !first.isEmpty, !second.isEmpty else {
            return .greatestFiniteMagnitude
        }
        var best = CGFloat.greatestFiniteMagnitude
        for a in first {
            for b in second {
                let candidate = distance(a, b)
                if candidate < best {
                    best = candidate
                }
            }
        }
        return best
    }

    private static func resample(_ stroke: [CGPoint], count: Int) -> [CGPoint] {
        guard stroke.count >= 2, count > 1 else { return stroke }
        var segmentLengths: [CGFloat] = []
        var total: CGFloat = 0
        for index in 1..<stroke.count {
            let length = distance(stroke[index - 1], stroke[index])
            segmentLengths.append(length)
            total += length
        }
        guard total > 0.0001 else {
            return Array(repeating: stroke[0], count: count)
        }

        let step = total / CGFloat(count - 1)
        var result: [CGPoint] = [stroke[0]]
        var accumulated: CGFloat = 0
        var target = step
        var index = 1

        while index < stroke.count && result.count < count {
            let segmentLength = segmentLengths[index - 1]
            if segmentLength > 0.0001 {
                while target <= accumulated + segmentLength && result.count < count {
                    let t = (target - accumulated) / segmentLength
                    result.append(interpolate(stroke[index - 1], stroke[index], t: t))
                    target += step
                }
            }
            accumulated += segmentLength
            index += 1
        }

        while result.count < count {
            guard let last = stroke.last else { break }
            result.append(last)
        }
        return result
    }

    private static func headingChangeIndices(
        _ stroke: [CGPoint],
        minAngle: CGFloat
    ) -> [Int] {
        guard stroke.count >= 5 else { return [] }
        var indices: [Int] = []
        for index in 2..<(stroke.count - 2) {
            let first = normalizedVector(from: stroke[index - 2], to: stroke[index])
            let second = normalizedVector(from: stroke[index], to: stroke[index + 2])
            let dot = max(-1, min(1, first.x * second.x + first.y * second.y))
            let angle = acos(dot)
            if angle >= minAngle {
                if let last = indices.last, index - last < 3 {
                    continue
                }
                indices.append(index)
            }
        }
        return indices
    }

    private static func isDot(_ stroke: [CGPoint], scale: CGFloat) -> Bool {
        let rect = boundingRect(of: [stroke])
        let size = max(rect.width, rect.height)
        let length = pathLength(stroke)
        return size < scale * 0.12 && length < scale * 0.25
    }

    private static func isClosed(_ stroke: [CGPoint], rect: CGRect) -> Bool {
        guard let first = stroke.first, let last = stroke.last else { return false }
        let size = max(rect.width, rect.height)
        guard size > 0.0001 else { return false }
        return distance(first, last) < size * 0.3
    }

    private static func straightness(_ stroke: [CGPoint]) -> CGFloat {
        guard let first = stroke.first, let last = stroke.last else { return 0 }
        let length = pathLength(stroke)
        guard length > 0.0001 else { return 0 }
        return distance(first, last) / length
    }

    private static func pathLength(_ stroke: [CGPoint]) -> CGFloat {
        guard stroke.count >= 2 else { return 0 }
        var total: CGFloat = 0
        for index in 1..<stroke.count {
            total += distance(stroke[index - 1], stroke[index])
        }
        return total
    }

    private static func boundingRect(of strokes: [[CGPoint]]) -> CGRect {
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

        guard found else { return .zero }
        return CGRect(
            x: minX,
            y: minY,
            width: max(0, maxX - minX),
            height: max(0, maxY - minY)
        )
    }

    private static func centroid(of stroke: [CGPoint]) -> CGPoint {
        guard !stroke.isEmpty else { return .zero }
        let sum = stroke.reduce(CGPoint.zero) { partial, point in
            CGPoint(x: partial.x + point.x, y: partial.y + point.y)
        }
        return CGPoint(
            x: sum.x / CGFloat(stroke.count),
            y: sum.y / CGFloat(stroke.count)
        )
    }

    private static func lineAngle(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        var angle = atan2(b.y - a.y, b.x - a.x)
        if angle < 0 { angle += .pi }
        if angle >= .pi { angle -= .pi }
        return angle
    }

    private static func distanceToAxis(_ angle: CGFloat) -> CGFloat {
        min(abs(angle), abs(angle - .pi / 2), abs(angle - .pi))
    }

    private static func segmentIntersection(
        _ a1: CGPoint,
        _ b1: CGPoint,
        _ a2: CGPoint,
        _ b2: CGPoint
    ) -> (t: CGFloat, u: CGFloat)? {
        let r = CGPoint(x: b1.x - a1.x, y: b1.y - a1.y)
        let s = CGPoint(x: b2.x - a2.x, y: b2.y - a2.y)
        let denominator = r.x * s.y - r.y * s.x
        guard abs(denominator) > 0.0001 else { return nil }
        let delta = CGPoint(x: a2.x - a1.x, y: a2.y - a1.y)
        let t = (delta.x * s.y - delta.y * s.x) / denominator
        let u = (delta.x * r.y - delta.y * r.x) / denominator
        return (t, u)
    }

    private static func normalizedVector(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let vector = CGPoint(x: b.x - a.x, y: b.y - a.y)
        let length = (vector.x * vector.x + vector.y * vector.y).squareRoot()
        guard length > 0.0001 else { return .zero }
        return CGPoint(x: vector.x / length, y: vector.y / length)
    }

    private static func rotate(_ vector: CGPoint, by angle: CGFloat) -> CGPoint {
        CGPoint(
            x: vector.x * cos(angle) - vector.y * sin(angle),
            y: vector.x * sin(angle) + vector.y * cos(angle)
        )
    }

    private static func add(_ point: CGPoint, _ vector: CGPoint, scale: CGFloat) -> CGPoint {
        CGPoint(x: point.x + vector.x * scale, y: point.y + vector.y * scale)
    }

    private static func interpolate(_ a: CGPoint, _ b: CGPoint, t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    private static func clamp(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 0), 1),
            y: min(max(point.y, 0), 1)
        )
    }
}
