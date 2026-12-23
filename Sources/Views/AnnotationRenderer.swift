import SwiftUI

struct AnnotationRenderer: View {
    let annotations: [Annotation]

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    for annotation in annotations {
                        switch annotation.body {
                        case .shape(let shape):
                            draw(
                                strokes: shape.strokes,
                                lineWidth: shape.lineWidth,
                                context: &context,
                                size: size
                            )
                        case .ink(let ink):
                            draw(
                                strokes: ink.strokes,
                                lineWidth: ink.lineWidth,
                                context: &context,
                                size: size
                            )
                        case .text:
                            break
                        }
                    }
                }
                .shadow(color: .black.opacity(0.55), radius: 1.5, x: 0, y: 1)

                ForEach(annotations) { annotation in
                    if case .text(let textBox) = annotation.body {
                        let rect = CGRect(
                            x: textBox.rect.minX * geometry.size.width,
                            y: textBox.rect.minY * geometry.size.height,
                            width: textBox.rect.width * geometry.size.width,
                            height: textBox.rect.height * geometry.size.height
                        )
                        Text(textBox.text)
                            .font(.system(size: textBox.fontSize * geometry.size.width))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                            .shadow(color: .black.opacity(0.6), radius: 1.5, x: 0, y: 1)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func draw(
        strokes: [[CGPoint]],
        lineWidth: CGFloat,
        context: inout GraphicsContext,
        size: CGSize
    ) {
        var path = Path()
        for stroke in strokes where !stroke.isEmpty {
            let first = stroke[0]
            path.move(
                to: CGPoint(
                    x: first.x * size.width,
                    y: first.y * size.height
                )
            )
            for point in stroke.dropFirst() {
                path.addLine(
                    to: CGPoint(
                        x: point.x * size.width,
                        y: point.y * size.height
                    )
                )
            }
        }
        context.stroke(
            path,
            with: .color(.white),
            style: StrokeStyle(
                lineWidth: max(1, lineWidth * size.width),
                lineCap: .round,
                lineJoin: .round
            )
        )
    }
}
