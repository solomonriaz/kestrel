import AppKit
import SwiftUI

enum KestrelTheme {
    static let emerald = Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)
    static let amber = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
    static let coral = Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255)
    static let slate = Color(red: 148 / 255, green: 163 / 255, blue: 184 / 255)
    static let cyan = Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)

    static let cardBackground = Color(nsColor: .controlBackgroundColor).opacity(0.65)
    static let subtleBorder = Color.primary.opacity(0.09)

    static func severityColor(_ severity: ConflictSeverity) -> Color {
        switch severity {
        case .critical: return coral
        case .warning: return amber
        case .info: return cyan
        }
    }

    static func archetypeColor(_ archetype: ServiceArchetype) -> Color {
        switch archetype {
        case .vite: return Color(red: 168 / 255, green: 85 / 255, blue: 247 / 255)
        case .nextjs, .system: return slate
        case .node, .postgres, .go: return emerald
        case .python, .swift: return cyan
        case .rust, .redis, .ruby, .ollama: return amber
        case .mysql, .mongo, .docker, .proxy, .storybook: return Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255)
        case .unknown: return slate
        }
    }
}

struct HairlineCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 12
    var padding: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(KestrelTheme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(KestrelTheme.subtleBorder, lineWidth: 0.75)
            )
    }
}

extension View {
    func kestrelCard(cornerRadius: CGFloat = 12, padding: CGFloat = 14) -> some View {
        modifier(HairlineCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}

struct StatusPill: View {
    let text: String
    let color: Color
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.28), lineWidth: 0.5))
    }
}

struct ArchetypeBadge: View {
    let archetype: ServiceArchetype
    var size: CGFloat = 28

    var body: some View {
        let color = KestrelTheme.archetypeColor(archetype)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(color.opacity(0.16))
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(color.opacity(0.35), lineWidth: 0.5)
            Image(systemName: archetype.symbolName)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}

struct SparklineChart: View {
    let values: [Double]
    var color: Color = KestrelTheme.emerald
    var minFloor: Double = 0
    var maxCeiling: Double? = nil

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pts = normalizedPoints(width: w, height: h)

            ZStack {
                if pts.count >= 2 {
                    Path { path in
                        path.move(to: CGPoint(x: pts[0].x, y: h))
                        for pt in pts {
                            path.addLine(to: pt)
                        }
                        path.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: h))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.28), color.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    Path { path in
                        path.move(to: pts[0])
                        for pt in pts.dropFirst() {
                            path.addLine(to: pt)
                        }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                } else {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: h * 0.8))
                        path.addLine(to: CGPoint(x: w, y: h * 0.8))
                    }
                    .stroke(color.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
        }
    }

    private func normalizedPoints(width: CGFloat, height: CGFloat) -> [CGPoint] {
        guard values.count >= 2 else { return [] }
        let upper = max(maxCeiling ?? (values.max() ?? 1), minFloor + 1)
        let span = upper - minFloor
        let stepX = width / CGFloat(max(values.count - 1, 1))
        return values.enumerated().map { idx, val in
            let clamped = min(max(val, minFloor), upper)
            let norm = (clamped - minFloor) / span
            let y = height - CGFloat(norm) * (height - 4) - 2
            return CGPoint(x: CGFloat(idx) * stepX, y: y)
        }
    }
}

struct ToastBanner: View {
    let message: String
    let isError: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? KestrelTheme.coral : KestrelTheme.emerald)
            Text(message)
                .font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(KestrelTheme.subtleBorder, lineWidth: 0.75))
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
    }
}
