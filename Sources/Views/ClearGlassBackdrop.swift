import SwiftUI
import UIKit

struct ClearGlassBackdrop: View {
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
                        .blur(radius: 7)
                } else {
                    Color.white.opacity(0.08)
                }

                Rectangle()
                    .fill(Color.white.opacity(0.04))
                    .glassEffect(.clear, in: .rect)

                LinearGradient(
                    colors: [
                        Color.white.opacity(0.22),
                        Color.clear,
                        Color.black.opacity(0.10)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
    }
}

struct GlassEngravedFrame: View {
    var cornerRadius: CGFloat = 24

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.92),
                            Color.white.opacity(0.28),
                            Color.black.opacity(0.42)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )

            RoundedRectangle(cornerRadius: cornerRadius - 1.4, style: .continuous)
                .strokeBorder(Color.black.opacity(0.22), lineWidth: 0.7)
                .padding(1.5)

            RoundedRectangle(cornerRadius: cornerRadius - 0.6, style: .continuous)
                .strokeBorder(Color.white.opacity(0.34), lineWidth: 0.5)
                .padding(0.4)
        }
        .allowsHitTesting(false)
    }
}
