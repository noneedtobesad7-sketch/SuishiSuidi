import SwiftUI
import UIKit

struct FoggedGlassBackdrop: View {
    let image: UIImage?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .blur(radius: 22)
                        .overlay {
                            Color.white.opacity(0.16)
                        }
                } else {
                    Color.white.opacity(0.2)
                }

                Image(uiImage: FogTexture.mist)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .opacity(0.28)
                    .blendMode(.softLight)
                    .allowsHitTesting(false)

                CondensationCanvas(size: geometry.size)
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
    }
}

struct WipedPhotoMask: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = max(0.08, min(progress, 1))
        let insetX = rect.width * (0.18 * (1 - clamped) + 0.035)
        let insetY = rect.height * (0.16 * (1 - clamped) + 0.03)
        let box = rect.insetBy(dx: insetX, dy: insetY)
        var path = Path()
        let steps = 56
        for index in 0...steps {
            let t = CGFloat(index) / CGFloat(steps) * .pi * 2
            let wobble = 1
                + 0.045 * sin(t * 3 + 0.4)
                + 0.028 * sin(t * 5 + 1.1)
                + 0.018 * cos(t * 7)
            let point = CGPoint(
                x: box.midX + cos(t) * box.width * 0.5 * wobble,
                y: box.midY + sin(t) * box.height * 0.5 * wobble
            )
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}

struct WipeEdgeDroplets: View {
    var progress: CGFloat

    var body: some View {
        Canvas { context, size in
            let mask = WipedPhotoMask(progress: progress).path(in: CGRect(origin: .zero, size: size))
            let samples = stride(from: 0, to: 56, by: 4)
            for index in samples {
                let t = CGFloat(index) / 56 * .pi * 2
                let point = edgePoint(t: t, size: size, progress: progress)
                let radius = 2.2 + CGFloat(index % 3)
                let drop = Path(ellipseIn: CGRect(
                    x: point.x - radius,
                    y: point.y - radius * 0.85,
                    width: radius * 2,
                    height: radius * 1.7
                ))
                context.fill(drop, with: .color(.white.opacity(0.28)))
                context.stroke(drop, with: .color(.white.opacity(0.45)), lineWidth: 0.6)
            }
            _ = mask
        }
        .allowsHitTesting(false)
    }

    private func edgePoint(t: CGFloat, size: CGSize, progress: CGFloat) -> CGPoint {
        let clamped = max(0.08, min(progress, 1))
        let insetX = size.width * (0.18 * (1 - clamped) + 0.035)
        let insetY = size.height * (0.16 * (1 - clamped) + 0.03)
        let box = CGRect(origin: .zero, size: size).insetBy(dx: insetX, dy: insetY)
        let wobble = 1
            + 0.045 * sin(t * 3 + 0.4)
            + 0.028 * sin(t * 5 + 1.1)
            + 0.018 * cos(t * 7)
        return CGPoint(
            x: box.midX + cos(t) * box.width * 0.5 * wobble,
            y: box.midY + sin(t) * box.height * 0.5 * wobble
        )
    }
}

private struct CondensationCanvas: View {
    let size: CGSize

    var body: some View {
        Canvas { context, canvasSize in
            var generator = SeededGenerator(seed: 27)
            for _ in 0..<46 {
                let x = CGFloat.random(in: 0...canvasSize.width, using: &generator)
                let y = CGFloat.random(in: 0...canvasSize.height, using: &generator)
                let radius = CGFloat.random(in: 1.6...5.4, using: &generator)
                let drop = Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 1.7))
                context.fill(drop, with: .color(.white.opacity(0.20)))
                let highlight = Path(ellipseIn: CGRect(
                    x: x + radius * 0.35,
                    y: y + radius * 0.25,
                    width: radius * 0.7,
                    height: radius * 0.45
                ))
                context.fill(highlight, with: .color(.white.opacity(0.55)))
            }

            for index in 0..<5 {
                let x = canvasSize.width * (0.12 + CGFloat(index) * 0.18)
                var trail = Path()
                trail.move(to: CGPoint(x: x, y: canvasSize.height * 0.08))
                trail.addQuadCurve(
                    to: CGPoint(x: x + 6, y: canvasSize.height * 0.42),
                    control: CGPoint(x: x - 4, y: canvasSize.height * 0.24)
                )
                context.stroke(trail, with: .color(.white.opacity(0.16)), lineWidth: 1.1)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

private enum FogTexture {
    static let mist: UIImage = makeMist()

    private static func makeMist() -> UIImage {
        let side = 96
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { context in
            var generator = SeededGenerator(seed: 11)
            for y in 0..<side {
                for x in 0..<side {
                    let value = CGFloat.random(in: 0.35...0.85, using: &generator)
                    UIColor(white: value, alpha: 1).setFill()
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
