import AIBoardCore
import AppKit
import SwiftUI

extension Color {
    init(_ light: UInt32, _ dark: UInt32, alpha: (Double, Double) = (1, 1)) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255,
                           alpha: isDark ? alpha.1 : alpha.0)
        })
    }
}

enum Ink {
    static let text = Color(0x17191C, 0xF1F2F3)
    static let muted = Color(0x62686F, 0xA3A9B0)
    static let page = Color(0xFFFFFF, 0x232528)
    static let list = Color(0xF1F2F4, 0x1B1D20)
    static let line = Color(0x000000, 0xFFFFFF, alpha: (0.10, 0.12))
    static let hover = Color(0x000000, 0xFFFFFF, alpha: (0.05, 0.07))
    static let selection = Color(0x17191C, 0xF1F2F3, alpha: (0.12, 0.15))
    /// Only for an addition nobody has taken, and for the field being written.
    static let accent = Color(0xD63A1E, 0xFF7455)
    static let onAccent = Color(0xFFFFFF, 0x2A0B04)
    static let done = Color(0x23854A, 0x55CF83)
    static let progress = Color(0xC87800, 0xFFB340)

    static func status(_ status: BoardStatus) -> Color {
        switch status {
        case .draft: return Color(0x8A9097, 0x8F959C)
        case .toDo: return Color(0x4B5158, 0xC7CCD1)
        case .inProgress: return progress
        case .inReview: return Color(0x7446CF, 0xB797FF)
        case .done: return done
        }
    }
}

/// Twelve colours that carry white text. A project keeps its colour for life.
struct ProjectColor: Equatable {
    private static let palette: [UInt32] = [
        0x2B7A4B, 0xA8560F, 0x2A5FC4, 0xA13468, 0x5A4BB0, 0x0F7480, 0x8A3B2C, 0x4D6B1F, 0x7B3FA0, 0x8A6410, 0x35618A, 0xB03A3A
    ]
    static let loose = ProjectColor(hex: 0x4A525B)
    private let hex: UInt32

    private init(hex: UInt32) { self.hex = hex }
    init(index: Int) { hex = Self.palette[index % Self.palette.count] }

    var color: Color { Color(hex, hex) }
}

/// The status as a symbol: shape first, colour as support, the name on hover.
struct StatusSymbol: View {
    let status: BoardStatus
    var color: Color?
    var cut: Color = Ink.page

    var body: some View {
        let ink = color ?? Ink.status(status)
        ZStack {
            switch status {
            case .draft: Circle().strokeBorder(ink, style: StrokeStyle(lineWidth: 1.7, dash: [2.3, 2.2])).padding(1.2)
            case .toDo: Circle().strokeBorder(ink, lineWidth: 1.7).padding(1.2)
            case .inProgress:
                Circle().strokeBorder(ink, lineWidth: 1.7).padding(1.2)
                Path { $0.addArc(center: CGPoint(x: 8, y: 8), radius: 3.8, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false) }.fill(ink)
            case .inReview:
                Path { path in
                    path.move(to: CGPoint(x: 1.3, y: 8))
                    path.addCurve(to: CGPoint(x: 8, y: 3.7), control1: CGPoint(x: 3, y: 5.1), control2: CGPoint(x: 5.3, y: 3.7))
                    path.addCurve(to: CGPoint(x: 14.7, y: 8), control1: CGPoint(x: 10.7, y: 3.7), control2: CGPoint(x: 13, y: 5.1))
                    path.addCurve(to: CGPoint(x: 8, y: 12.3), control1: CGPoint(x: 13, y: 10.9), control2: CGPoint(x: 10.7, y: 12.3))
                    path.addCurve(to: CGPoint(x: 1.3, y: 8), control1: CGPoint(x: 5.3, y: 12.3), control2: CGPoint(x: 3, y: 10.9))
                    path.closeSubpath()
                }.stroke(ink, lineWidth: 1.7)
                Circle().fill(ink).frame(width: 4.6, height: 4.6)
            case .done:
                Circle().fill(ink).padding(1.2)
                Path { path in
                    path.move(to: CGPoint(x: 5, y: 8.2))
                    path.addLine(to: CGPoint(x: 7.1, y: 10.3))
                    path.addLine(to: CGPoint(x: 11.1, y: 6))
                }.stroke(cut, lineWidth: 1.8)
            }
        }
        .frame(width: 16, height: 16)
        .help(status.label)
        .accessibilityLabel(status.label)
    }
}

struct WaitingBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text("+\(count)")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Ink.onAccent)
                .padding(.horizontal, 6)
                .frame(height: 17)
                .background(Ink.accent, in: Capsule())
                .fixedSize()
                .help(count == 1 ? "1 addition waiting for an agent" : "\(count) additions waiting for an agent")
                .accessibilityLabel("\(count) waiting for an agent")
        }
    }
}

struct Chevron: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 1.3, y: 3))
            path.addLine(to: CGPoint(x: 4.5, y: 6.2))
            path.addLine(to: CGPoint(x: 7.7, y: 3))
        }
        .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        .frame(width: 9, height: 9)
        .accessibilityHidden(true)
    }
}

struct SolidButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Ink.page)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Ink.text.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 7))
            .fixedSize()
    }
}

struct OutlineButton: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Ink.text)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(hovered ? Ink.text : Ink.line, lineWidth: 1.5))
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .fixedSize()
    }
}

enum BoardClock {
    private static func format(_ template: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = template
        return formatter
    }
    private static let time = format("HH:mm"), day = format("d MMM"), month = format("MMM yyyy"), full = format("d MMMM yyyy, HH:mm")

    static func short(_ stamp: String, now: Date = Date()) -> String {
        guard let date = AIBoardTime.parseISO8601(stamp) else { return "" }
        if now.timeIntervalSince(date) < 60 { return "now" }
        if Calendar.current.isDate(date, inSameDayAs: now) { return time.string(from: date) }
        return Calendar.current.isDate(date, equalTo: now, toGranularity: .year) ? day.string(from: date) : month.string(from: date)
    }

    static func full(_ stamp: String) -> String { AIBoardTime.parseISO8601(stamp).map(full.string(from:)) ?? "" }
}

extension View {
    /// Dropping it into a terminal or a chat gives the agent a command to run.
    func drags(_ task: BoardTask, addition: Int? = nil) -> some View {
        onDrag { NSItemProvider(object: "ai-board task show \(task.id)\(addition.map { ".\($0)" } ?? "")" as NSString) }
    }
}
