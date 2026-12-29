import Foundation
import CoreGraphics
import CoreLocation
import SwiftUI
import UIKit

enum AppMode {
    case camera
    case review
}

enum AnnotationTool: String, Hashable, Equatable {
    case idle
    case marker
    case text
}

enum ShapeKind: String, CaseIterable, Identifiable {
    case line
    case arrow
    case rectangle
    case ellipse
    case triangle
    case diamond
    case pentagon
    case hexagon
    case star
    case heart
    case speechBubble
    case cloud
    case check
    case cross
    case plus
    case questionMark
    case exclamationMark
    case wavyLine

    var id: String { rawValue }

    var title: String {
        switch self {
        case .line: return "直线"
        case .arrow: return "箭头"
        case .rectangle: return "矩形"
        case .ellipse: return "圆/椭圆"
        case .triangle: return "三角形"
        case .diamond: return "菱形"
        case .pentagon: return "五边形"
        case .hexagon: return "六边形"
        case .star: return "星形"
        case .heart: return "心形"
        case .speechBubble: return "对话框"
        case .cloud: return "云朵"
        case .check: return "对勾"
        case .cross: return "叉号"
        case .plus: return "加号"
        case .questionMark: return "问号"
        case .exclamationMark: return "感叹号"
        case .wavyLine: return "波浪线"
        }
    }
}

enum TimeWatermarkFormat: String, CaseIterable, Identifiable {
    case dateTimeSeconds
    case dateTime
    case dateOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dateTimeSeconds: return "日期 + 时分秒"
        case .dateTime: return "日期 + 时分"
        case .dateOnly: return "仅日期"
        }
    }
}

enum HandwritingLanguageMode: String, CaseIterable, Identifiable {
    case mixed
    case chinese
    case english

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mixed: return "中英"
        case .chinese: return "中文"
        case .english: return "English"
        }
    }
}

enum StrokeWidthOption: String, CaseIterable, Identifiable {
    case thin
    case medium
    case thick

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thin: return "细"
        case .medium: return "中"
        case .thick: return "粗"
        }
    }

    var points: CGFloat {
        switch self {
        case .thin: return 3
        case .medium: return 6
        case .thick: return 10
        }
    }

    var normalizedWidth: CGFloat {
        LayoutMetrics.normalizedLineWidth(points: points)
    }
}

struct AnnotationColor: Equatable, Hashable {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat
    var opacity: CGFloat

    init(red: CGFloat, green: CGFloat, blue: CGFloat, opacity: CGFloat = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }

    init(_ color: Color) {
        let uiColor = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var opacity: CGFloat = 0
        if uiColor.getRed(&red, green: &green, blue: &blue, alpha: &opacity) {
            self.init(red: red, green: green, blue: blue, opacity: opacity)
        } else {
            self = .white
        }
    }

    static let white = AnnotationColor(red: 1, green: 1, blue: 1)
    static let redSwatch = AnnotationColor(red: 1, green: 0.231, blue: 0.188)
    static let yellow = AnnotationColor(red: 1, green: 0.800, blue: 0)
    static let green = AnnotationColor(red: 0.204, green: 0.780, blue: 0.349)
    static let blue = AnnotationColor(red: 0, green: 0.478, blue: 1)
    static let orange = AnnotationColor(red: 1, green: 0.584, blue: 0)
    static let black = AnnotationColor(red: 0, green: 0, blue: 0)

    static let palette: [AnnotationColor] = [
        .white, .redSwatch, .yellow, .green, .blue, .orange, .black
    ]

    var color: Color {
        Color(red: red, green: green, blue: blue, opacity: opacity)
    }

    var uiColor: UIColor {
        UIColor(red: red, green: green, blue: blue, alpha: opacity)
    }
}

struct ShapeAnnotation {
    var kind: ShapeKind
    var strokes: [[CGPoint]]
    var lineWidth: CGFloat
    var color: AnnotationColor
}

struct InkAnnotation {
    var strokes: [[CGPoint]]
    var lineWidth: CGFloat
    var color: AnnotationColor
}

struct TextBoxAnnotation {
    var rect: CGRect
    var text: String
    var fontSize: CGFloat
    var color: AnnotationColor
}

enum AnnotationBody {
    case shape(ShapeAnnotation)
    case ink(InkAnnotation)
    case text(TextBoxAnnotation)
}

struct Annotation: Identifiable {
    let id: UUID
    var body: AnnotationBody

    init(id: UUID = UUID(), body: AnnotationBody) {
        self.id = id
        self.body = body
    }

    var inkStrokes: [[CGPoint]]? {
        switch body {
        case .ink(let ink):
            return ink.strokes
        case .shape(let shape) where shape.kind == .line:
            return shape.strokes
        default:
            return nil
        }
    }

    var color: AnnotationColor {
        switch body {
        case .shape(let shape): return shape.color
        case .ink(let ink): return ink.color
        case .text(let text): return text.color
        }
    }

    var boundingBox: CGRect {
        switch body {
        case .shape(let shape):
            return Self.boundingBox(of: shape.strokes, padding: max(0.018, shape.lineWidth * 1.8))
        case .ink(let ink):
            return Self.boundingBox(of: ink.strokes, padding: max(0.018, ink.lineWidth * 1.8))
        case .text(let text):
            return text.rect.insetBy(dx: -0.01, dy: -0.01)
        }
    }

    mutating func recolor(_ color: AnnotationColor) {
        switch body {
        case .shape(var shape):
            shape.color = color
            body = .shape(shape)
        case .ink(var ink):
            ink.color = color
            body = .ink(ink)
        case .text(var text):
            text.color = color
            body = .text(text)
        }
    }

    mutating func translate(by delta: CGPoint) {
        switch body {
        case .shape(var shape):
            let box = Self.boundingBox(of: shape.strokes, padding: 0)
            let clamped = Self.clampedDelta(delta, box: box)
            shape.strokes = Self.translated(shape.strokes, by: clamped)
            body = .shape(shape)
        case .ink(var ink):
            let box = Self.boundingBox(of: ink.strokes, padding: 0)
            let clamped = Self.clampedDelta(delta, box: box)
            ink.strokes = Self.translated(ink.strokes, by: clamped)
            body = .ink(ink)
        case .text(var text):
            var rect = text.rect
            rect.origin.x += delta.x
            rect.origin.y += delta.y
            rect.origin.x = min(max(rect.origin.x, 0), max(0, 1 - rect.width))
            rect.origin.y = min(max(rect.origin.y, 0), max(0, 1 - rect.height))
            text.rect = rect
            body = .text(text)
        }
    }

    mutating func scaleText(to fontSize: CGFloat) {
        guard case .text(var text) = body else { return }
        text.fontSize = min(max(fontSize, 0.018), 0.16)
        body = .text(text)
    }

    mutating func updateText(_ value: String, fontSize: CGFloat) {
        guard case .text(var text) = body else { return }
        text.text = value
        text.fontSize = fontSize
        body = .text(text)
    }

    func contains(_ point: CGPoint) -> Bool {
        boundingBox.contains(point)
    }

    private static func boundingBox(of strokes: [[CGPoint]], padding: CGFloat) -> CGRect {
        let points = strokes.flatMap { $0 }
        guard let first = points.first else { return .zero }
        var minX = first.x
        var minY = first.y
        var maxX = first.x
        var maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x)
            minY = min(minY, point.y)
            maxX = max(maxX, point.x)
            maxY = max(maxY, point.y)
        }
        return CGRect(
            x: minX - padding,
            y: minY - padding,
            width: max(0.02, maxX - minX) + padding * 2,
            height: max(0.02, maxY - minY) + padding * 2
        )
    }

    private static func translated(_ strokes: [[CGPoint]], by delta: CGPoint) -> [[CGPoint]] {
        strokes.map { stroke in
            stroke.map { CGPoint(x: $0.x + delta.x, y: $0.y + delta.y) }
        }
    }

    private static func clampedDelta(_ delta: CGPoint, box: CGRect) -> CGPoint {
        var dx = delta.x
        var dy = delta.y
        if box.minX + dx < 0 { dx = -box.minX }
        if box.maxX + dx > 1 { dx = 1 - box.maxX }
        if box.minY + dy < 0 { dy = -box.minY }
        if box.maxY + dy > 1 { dy = 1 - box.maxY }
        return CGPoint(x: dx, y: dy)
    }
}

struct GeoCoordinate: Equatable {
    var latitude: Double
    var longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ coordinate: CLLocationCoordinate2D) {
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
    }

    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var isValid: Bool {
        CLLocationCoordinate2DIsValid(clCoordinate)
            && latitude >= -90 && latitude <= 90
            && longitude >= -180 && longitude <= 180
    }

    func roundedApproximate() -> GeoCoordinate {
        GeoCoordinate(
            latitude: (latitude * 100).rounded() / 100,
            longitude: (longitude * 100).rounded() / 100
        )
    }
}

enum LayoutMetrics {
    static let previewReferenceWidth: CGFloat = 390
    static let annotationLineWidth: CGFloat = 6 / 390
    static let watermarkTimeFontRatio: CGFloat = 0.040
    static let watermarkLocationFontRatio: CGFloat = 0.032
    static let watermarkCoordinateFontRatio: CGFloat = 0.028
    static let watermarkPaddingRatio: CGFloat = 0.035
    static let watermarkSpacingRatio: CGFloat = 0.006
    static let textBoxPaddingRatio: CGFloat = 0.006

    static func normalizedLineWidth(points: CGFloat) -> CGFloat {
        points / previewReferenceWidth
    }
}

enum WatermarkFormatter {
    private static let dateTimeSecondsFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private static let dateOnlyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func timeString(
        _ date: Date,
        format: TimeWatermarkFormat = .dateTimeSeconds
    ) -> String {
        switch format {
        case .dateTimeSeconds:
            return dateTimeSecondsFormatter.string(from: date)
        case .dateTime:
            return dateTimeFormatter.string(from: date)
        case .dateOnly:
            return dateOnlyFormatter.string(from: date)
        }
    }

    static func parseTime(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let formatters = [
            dateTimeSecondsFormatter,
            dateTimeFormatter,
            dateOnlyFormatter
        ]
        for formatter in formatters {
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        return nil
    }

    static func coordinateString(
        _ coordinate: GeoCoordinate?,
        approximate: Bool = false
    ) -> String {
        guard let coordinate, coordinate.isValid else { return "" }
        let value = approximate ? coordinate.roundedApproximate() : coordinate
        let latHemisphere = value.latitude >= 0 ? "N" : "S"
        let lonHemisphere = value.longitude >= 0 ? "E" : "W"
        let formatted: String
        if approximate {
            formatted = String(
                format: "%.2f°%@  %.2f°%@",
                abs(value.latitude),
                latHemisphere,
                abs(value.longitude),
                lonHemisphere
            )
            return "约 \(formatted)"
        }
        formatted = String(
            format: "%.5f°%@  %.5f°%@",
            abs(value.latitude),
            latHemisphere,
            abs(value.longitude),
            lonHemisphere
        )
        return formatted
    }
}
