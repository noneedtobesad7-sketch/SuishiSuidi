import SwiftUI

struct AnnotationRenderer: View {
    let annotations: [Annotation]
    var selectedID: UUID?

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    for annotation in annotations {
                        switch annotation.body {
                        case .shape(let shape):
                            BrushStroke.draw(
                                strokes: shape.strokes,
                                lineWidth: shape.lineWidth,
                                color: shape.color.color,
                                in: &context,
                                size: size
                            )
                        case .ink(let ink):
                            BrushStroke.draw(
                                strokes: ink.strokes,
                                lineWidth: ink.lineWidth,
                                color: ink.color.color,
                                in: &context,
                                size: size
                            )
                        case .text:
                            break
                        }
                    }
                }

                ForEach(annotations) { annotation in
                    if case .text(let textBox) = annotation.body {
                        let rect = displayRect(textBox.rect, in: geometry.size)
                        Text(textBox.text)
                            .font(.system(size: textBox.fontSize * geometry.size.width))
                            .foregroundStyle(textBox.color.color)
                            .multilineTextAlignment(.center)
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                            .shadow(color: .black.opacity(0.45), radius: 1.2, x: 0, y: 1)
                    }
                }

                if let selected = annotations.first(where: { $0.id == selectedID }) {
                    let box = displayRect(selected.boundingBox, in: geometry.size)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(
                            Color.white.opacity(0.92),
                            style: StrokeStyle(lineWidth: 1.4, dash: [5, 4])
                        )
                        .frame(width: max(box.width, 18), height: max(box.height, 18))
                        .position(x: box.midX, y: box.midY)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func displayRect(_ rect: CGRect, in size: CGSize) -> CGRect {
        CGRect(
            x: rect.minX * size.width,
            y: rect.minY * size.height,
            width: rect.width * size.width,
            height: rect.height * size.height
        )
    }
}
