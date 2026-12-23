import Foundation
import CoreGraphics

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
}

enum LayoutMetrics {
    static let annotationLineWidth: CGFloat = 0.006
    static let watermarkTimeFontRatio: CGFloat = 0.040
    static let watermarkLocationFontRatio: CGFloat = 0.032
    static let watermarkPaddingRatio: CGFloat = 0.035
    static let watermarkSpacingRatio: CGFloat = 0.006
    static let textBoxPaddingRatio: CGFloat = 0.006
}

enum WatermarkFormatter {
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func timeString(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }
}
