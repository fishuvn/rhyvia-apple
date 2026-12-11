import SwiftUI

/// Each destination has a distinct silhouette as well as a color.
enum ArcadeScene: CaseIterable {
    case map, songs, community, profile

    var ink: Color {
        switch self {
        case .map: Color(red: 0.12, green: 0.09, blue: 0.32)
        case .songs: Color(red: 0.24, green: 0.05, blue: 0.38)
        case .community: Color(red: 0.04, green: 0.16, blue: 0.35)
        case .profile: Color(red: 0.27, green: 0.06, blue: 0.21)
        }
    }

    var flare: Color {
        switch self {
        case .map: Color(red: 0.40, green: 0.21, blue: 0.98)
        case .songs: Color(red: 0.97, green: 0.09, blue: 0.52)
        case .community: Color(red: 0.08, green: 0.38, blue: 0.99)
        case .profile: Color(red: 1, green: 0.27, blue: 0.26)
        }
    }

    var highlight: Color {
        switch self {
        case .map, .community: Color(red: 0.24, green: 1, blue: 0.86)
        case .songs, .profile: Color(red: 1, green: 0.89, blue: 0.23)
        }
    }

    var symbol: String {
        switch self {
        case .map: "mappin"
        case .songs: "music.note"
        case .community: "bubble.left.and.bubble.right.fill"
        case .profile: "gamecontroller.fill"
        }
    }
}

/// The artwork scales with its container, never with the length of a localized title.
struct ArcadeArtwork: View {
    let scene: ArcadeScene
    var catalogIndex: Int?

    private var highlight: Color {
        guard let catalogIndex else { return scene.highlight }
        let colors: [Color] = [
            Color(red: 0.65, green: 1, blue: 0.41), ArcadeScene.songs.highlight,
            ArcadeScene.map.highlight, Color(red: 1, green: 0.56, blue: 0.84),
            Color(red: 0.52, green: 0.81, blue: 1), Color(red: 1, green: 0.66, blue: 0.40)
        ]
        return colors[abs(catalogIndex % colors.count)]
    }

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                Canvas { context, size in
                    let unit = min(size.width, size.height) / 100
                    context.translateBy(x: size.width / 2, y: size.height / 2)
                    context.scaleBy(x: unit, y: unit)
                    drawRecord(in: &context)
                    drawStars(in: &context)
                }
                Image(systemName: scene.symbol)
                    .font(.system(size: side * 0.30, weight: .black))
                    .foregroundStyle(scene.ink)
                    .rotationEffect(.degrees(-12))
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func drawRecord(in context: inout GraphicsContext) {
        func ring(_ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        }
        context.fill(ring(41), with: .color(scene.ink))
        context.stroke(ring(41), with: .color(.white), lineWidth: 2)
        for radius in [30, 34, 38] {
            context.stroke(ring(CGFloat(radius)), with: .color(.white.opacity(0.24)), lineWidth: 1)
        }
        for angle in [120, 300] {
            var arc = Path()
            arc.addArc(center: .zero, radius: 35, startAngle: .degrees(Double(angle)),
                       endAngle: .degrees(Double(angle + 36)), clockwise: false)
            context.stroke(arc, with: .color(highlight), lineWidth: 5)
        }
        context.fill(ring(25), with: .color(highlight))
    }

    private func drawStars(in context: inout GraphicsContext) {
        for (xPos, yPos, radius) in [(-35.0, -28.0, 11.0), (35, 28, 8), (38, -34, 5)] {
            var star = Path()
            for index in 0..<8 {
                let angle = Double(index) * Double.pi / 4
                let length = index.isMultiple(of: 2) ? radius : radius * 0.30
                let point = CGPoint(x: xPos + length * cos(angle), y: yPos + length * sin(angle))
                if index == 0 { star.move(to: point) } else { star.addLine(to: point) }
            }
            star.closeSubpath()
            context.fill(star, with: .color(.white))
        }
    }
}

struct ArcadeBackdrop: View {
    let scene: ArcadeScene

    var body: some View {
        LinearGradient(stops: [
            .init(color: scene.ink, location: 0),
            .init(color: scene.ink, location: 0.48),
            .init(color: scene.flare, location: 1)
        ], startPoint: .leading, endPoint: .trailing)
        .overlay {
            Canvas { context, size in
                for index in 0..<7 {
                    let start = size.width * 0.62 + CGFloat(index) * 24
                    var line = Path()
                    line.move(to: CGPoint(x: start, y: 0))
                    line.addLine(to: CGPoint(x: start - size.height * 0.62, y: size.height))
                    let color = index == 2 ? scene.highlight : .white.opacity(0.24)
                    context.stroke(line, with: .color(color), lineWidth: index == 2 ? 4 : 1.5)
                }
            }
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0.48),
                .init(color: .black, location: 0.79)
            ], startPoint: .leading, endPoint: .trailing))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct ArcadeBanner: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let scene: ArcadeScene
    let title: String
    let detail: String
    var actionable = true

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(.title2, design: .rounded, weight: .black).italic())
                    if actionable {
                        Image(systemName: "chevron.right.circle.fill")
                            .font(.body.bold())
                            .foregroundStyle(scene.highlight)
                            .accessibilityHidden(true)
                    }
                }
                Text(detail)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.94))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize {
                ArcadeArtwork(scene: scene)
                    .frame(width: 96, height: 96)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, minHeight: 112)
        .foregroundStyle(.white)
        .background(ArcadeBackdrop(scene: scene))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
