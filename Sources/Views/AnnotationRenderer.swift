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
                            BrushStroke.draw(
                                strokes: shape.strokes,
                                lineWidth: shape.lineWidth,
                                color: .white,
                                in: &context,
                                size: size,
                                paintStyle: false
                            )
                        case .ink(let ink):
                            BrushStroke.draw(
                                strokes: ink.strokes,
                                lineWidth: ink.lineWidth,
                                color: .white,
                                in: &context,
                                size: size,
                                paintStyle: true
                            )
                        case .text:
                            break
                        }
                    }
                }
                .shadow(color: .black.opacity(0.5), radius: 1.4, x: 0, y: 1)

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
}
