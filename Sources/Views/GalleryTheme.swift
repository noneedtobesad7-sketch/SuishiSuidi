import SwiftUI

enum GalleryTheme {
    static let wall = Color(red: 0.090, green: 0.082, blue: 0.075)
    static let wallLift = Color(red: 0.145, green: 0.125, blue: 0.108)
    static let ivory = Color(red: 0.953, green: 0.925, blue: 0.855)
    static let stone = Color(red: 0.745, green: 0.690, blue: 0.600)
    static let brass = Color(red: 0.769, green: 0.643, blue: 0.416)
    static let brassDeep = Color(red: 0.545, green: 0.412, blue: 0.235)
    static let mat = Color(red: 0.949, green: 0.925, blue: 0.882)
    static let walnut = Color(red: 0.361, green: 0.227, blue: 0.145)
    static let walnutDeep = Color(red: 0.196, green: 0.122, blue: 0.078)
    static let oak = Color(red: 0.545, green: 0.365, blue: 0.216)
    static let plaque = Color(red: 0.176, green: 0.153, blue: 0.133)
    static let ink = Color(red: 0.227, green: 0.165, blue: 0.110)
    static let ceramic = Color(red: 0.937, green: 0.894, blue: 0.816)
    static let ceramicDeep = Color(red: 0.851, green: 0.769, blue: 0.639)
    static let save = Color(red: 0.651, green: 0.365, blue: 0.247)
}

struct GalleryWallBackground: View {
    var body: some View {
        ZStack {
            GalleryTheme.wall
            RadialGradient(
                colors: [
                    GalleryTheme.wallLift.opacity(0.95),
                    GalleryTheme.wall.opacity(0.2),
                    Color.black.opacity(0.55)
                ],
                center: .center,
                startRadius: 40,
                endRadius: 520
            )
            LinearGradient(
                colors: [
                    Color.white.opacity(0.05),
                    Color.clear,
                    Color.black.opacity(0.28)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

struct GalleryPictureFrame<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            .padding(3)
            .background(GalleryTheme.mat)
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                GalleryTheme.oak,
                                GalleryTheme.walnut,
                                GalleryTheme.walnutDeep,
                                GalleryTheme.oak.opacity(0.92)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.28),
                                        GalleryTheme.brass.opacity(0.18),
                                        Color.black.opacity(0.45)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.2
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(Color.black.opacity(0.28), lineWidth: 1)
                            .padding(8)
                    )
                    .shadow(color: Color.black.opacity(0.55), radius: 16, x: 0, y: 10)
                    .shadow(color: GalleryTheme.brass.opacity(0.12), radius: 2, x: 0, y: 0)
            )
    }
}

struct ArtistPaletteShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let tray = rect.insetBy(dx: 1, dy: 1)
        path.addRoundedRect(
            in: tray,
            cornerSize: CGSize(width: 34, height: 34),
            style: .continuous
        )

        let hole: CGFloat = 34
        path.addEllipse(
            in: CGRect(
                x: tray.minX + 16,
                y: tray.midY - hole / 2,
                width: hole,
                height: hole
            )
        )
        return path
    }
}

struct ArtistPaletteTray<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(.leading, 58)
            .padding(.trailing, 14)
            .padding(.vertical, 12)
            .background(
                ArtistPaletteShape()
                    .fill(
                        LinearGradient(
                            colors: [
                                GalleryTheme.ceramic,
                                GalleryTheme.ceramicDeep,
                                Color(red: 0.745, green: 0.620, blue: 0.455)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        style: FillStyle(eoFill: true)
                    )
                    .overlay(
                        ArtistPaletteShape()
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.7),
                                        GalleryTheme.oak.opacity(0.55),
                                        GalleryTheme.walnut.opacity(0.7)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                style: StrokeStyle(lineWidth: 1.4)
                            )
                    )
                    .shadow(color: Color.black.opacity(0.38), radius: 12, x: 0, y: 6)
            )
    }
}

struct PaintDab: View {
    let color: Color
    var selected: Bool = false
    var custom: Bool = false

    var body: some View {
        ZStack {
            Ellipse()
                .fill(Color.black.opacity(0.18))
                .frame(width: 26, height: 18)
                .offset(y: 5)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(custom ? 0.55 : 0.42),
                            color,
                            color.opacity(0.82)
                        ],
                        center: UnitPoint(x: 0.32, y: 0.28),
                        startRadius: 1,
                        endRadius: 16
                    )
                )
                .frame(width: 26, height: 26)
                .overlay(
                    Circle()
                        .stroke(
                            selected ? GalleryTheme.ink : Color.white.opacity(0.35),
                            lineWidth: selected ? 2.2 : 0.8
                        )
                )
                .overlay(
                    Circle()
                        .stroke(GalleryTheme.brass.opacity(selected ? 0.9 : 0), lineWidth: 1)
                        .padding(-3)
                )

            if custom {
                Circle()
                    .stroke(
                        AngularGradient(
                            colors: [.red, .yellow, .green, .blue, .purple, .red],
                            center: .center
                        ),
                        lineWidth: 2
                    )
                    .frame(width: 26, height: 26)
            }
        }
        .frame(width: 30, height: 32)
    }
}
