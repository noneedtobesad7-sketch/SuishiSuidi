import Foundation
import CoreGraphics
import CoreLocation

enum AppMode {
    case camera
    case review
}

enum AnnotationTool: Equatable {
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

struct ShapeAnnotation {
    var kind: ShapeKind
    var strokes: [[CGPoint]]
    var lineWidth: CGFloat
}

struct InkAnnotation {
    var strokes: [[CGPoint]]
    var lineWidth: CGFloat
}

struct TextBoxAnnotation {
    var rect: CGRect
    var text: String
    var fontSize: CGFloat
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
}

enum LayoutMetrics {
    static let annotationLineWidth: CGFloat = 0.013
    static let watermarkTimeFontRatio: CGFloat = 0.040
    static let watermarkLocationFontRatio: CGFloat = 0.032
    static let watermarkCoordinateFontRatio: CGFloat = 0.028
    static let watermarkPaddingRatio: CGFloat = 0.035
    static let watermarkSpacingRatio: CGFloat = 0.006
    static let textBoxPaddingRatio: CGFloat = 0.006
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

    static func coordinateString(_ coordinate: GeoCoordinate?) -> String {
        guard let coordinate, coordinate.isValid else { return "" }
        let latHemisphere = coordinate.latitude >= 0 ? "N" : "S"
        let lonHemisphere = coordinate.longitude >= 0 ? "E" : "W"
        return String(
            format: "%.5f°%@  %.5f°%@",
            abs(coordinate.latitude),
            latHemisphere,
            abs(coordinate.longitude),
            lonHemisphere
        )
    }
}
