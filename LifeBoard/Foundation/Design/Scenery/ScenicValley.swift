import SwiftUI

/// The two compact landscapes share a 420-point horizon. Grow the sky above
/// it when the header wraps. Keep the disc and stars circular on narrow panes.
struct ScenicValley {
    let kind: ScenicLandscape.Kind
    let palette: ScenicPalette
    let paper: Color
    let solid: Bool
    let time: Double
    let readingWidth: CGFloat
    var toolbar = false

    private var moon: Bool { kind.lunar }

    func paint(_ context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let height: CGFloat = moon ? 135 : 116
        let scale = min(1, size.width / 420, size.height / height)
        let width = size.width / scale
        let top = height - size.height / scale
        let left = 420 - width
        context.translateBy(x: size.width - 420 * scale, y: size.height - height * scale)
        context.scaleBy(x: scale, y: scale)
        let bounds = Path(CGRect(x: left, y: top, width: width, height: height - top))
        let sky = Gradient(stops: [
            .init(color: palette.zenith, location: 0),
            .init(color: palette.horizon, location: moon ? 0.65 : 0.82),
            .init(color: moon ? palette.glow : palette.horizon, location: 1)
        ])
        context.fill(bounds, with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: height)))
        var skyDetail = context
        if toolbar { skyDetail.translateBy(x: -110, y: 0) }
        celestial(&skyDetail)
        if !solid { clouds(&context) }
        if moon { evening(&context, left: left) } else { morning(&context, left: left) }

        // Keep the reading edge at the same exposure through every frame.
        // Long locales push the wash across the disc before they reach it.
        let end = max(146, left + readingWidth / scale)
        let wash = palette.zenith
        let edge: CGFloat = moon ? 89 : 86
        let field = Path(CGRect(x: left, y: top, width: width, height: edge - top))
        if solid {
            context.fill(field, with: .linearGradient(Gradient(colors: [wash, wash.opacity(0)]),
                startPoint: CGPoint(x: end, y: 0), endPoint: CGPoint(x: end + 74, y: 0)))
        } else {
            let strength: Double = moon ? 0.86 : 0.70
            context.fill(field, with: .linearGradient(Gradient(colors: [wash.opacity(strength), wash.opacity(0)]),
                startPoint: CGPoint(x: end, y: 0), endPoint: CGPoint(x: end + 100, y: 0)))
        }
        paperEdge(&context, left: left, height: height)
    }

    private func celestial(_ context: inout GraphicsContext) {
        let centre = CGPoint(x: 315, y: moon ? 42 : (kind == .midday ? 38 : 54))
        let light = palette.light
        let glow = Gradient(colors: [light.opacity(0.43 - 0.16 * SkyLight.cover(time)), light.opacity(0)])
        context.fill(Path(ellipseIn: CGRect(x: centre.x - 68, y: centre.y - 68, width: 136, height: 136)),
                     with: .radialGradient(glow, center: centre, startRadius: 12, endRadius: 68))
        if moon {
            // The two arcs share endpoints. The cutout reveals the actual sky.
            var crescent = Path()
            crescent.move(to: CGPoint(x: 324, y: 22))
            crescent.addCurve(to: CGPoint(x: 335, y: 55), control1: CGPoint(x: 289, y: 12),
                              control2: CGPoint(x: 284, y: 81))
            crescent.addCurve(to: CGPoint(x: 324, y: 22), control1: CGPoint(x: 318, y: 52),
                              control2: CGPoint(x: 313, y: 35))
            context.fill(crescent, with: .color(light))
            if !solid { stars(&context) }
        } else {
            context.fill(Path(ellipseIn: CGRect(x: centre.x - 29, y: centre.y - 29, width: 58, height: 58)),
                         with: .color(light))
        }
    }

    private func stars(_ context: inout GraphicsContext) {
        let points: [(CGFloat, CGFloat)] = [(232,28),(221,51),(290,13),(346,32),(263,57),(361,53),
                                           (383,19),(205,15),(276,34),(328,19),(252,15),(374,38)]
        for (i, p) in points.enumerated() {
            let radius: CGFloat = i == 8 ? 1.4 : 0.95
            let path: Path
            if i >= 10 {
                let ray: CGFloat = i == 10 ? 4.5 : 3
                path = polygon([(p.0,p.1-ray),(p.0+1,p.1-1),(p.0+ray,p.1),(p.0+1,p.1+1),
                                (p.0,p.1+ray),(p.0-1,p.1+1),(p.0-ray,p.1),(p.0-1,p.1-1)])
            } else {
                path = Path(ellipseIn: CGRect(x: p.0-radius, y: p.1-radius, width: 2*radius, height: 2*radius))
            }
            let shine = ScenicMotion.starlight(time: time, index: i)
            context.fill(path, with: .color(palette.light.opacity(shine)))
        }
    }

    private func clouds(_ context: inout GraphicsContext) {
        var bank = Path()
        bank.move(to: CGPoint(x: 181, y: 43))
        bank.addQuadCurve(to: CGPoint(x: 235, y: 39), control: CGPoint(x: 211, y: 35))
        bank.addQuadCurve(to: CGPoint(x: 279, y: 37), control: CGPoint(x: 253, y: 25))
        bank.addQuadCurve(to: CGPoint(x: 316, y: 44), control: CGPoint(x: 299, y: 36))
        bank.closeSubpath()
        let wind = SkyLight.wind(time)
        let offset = moon ? CGPoint(x: -22 + wind * 135, y: 9) : CGPoint(x: wind * 135, y: 0)
        context.fill(bank.offsetBy(dx: offset.x, dy: offset.y), with: .color(palette.light.opacity(moon ? 0.19 : 0.49)))
        if moon {
            let distant = bank.applying(CGAffineTransform(scaleX: 0.83, y: 0.62))
            context.fill(distant.offsetBy(dx: 126 + 96 * SkyLight.wind(time + 32), dy: 37),
                         with: .color(palette.light.opacity(0.16)))
        }
    }

    private func morning(_ context: inout GraphicsContext, left: CGFloat) {
        let ridge = polygon([(126,100),(193,69),(216,72),(256,51),(282,67),(301,65),(318,71),
                             (353,57),(388,66),(420,47),(420,116),(126,116)])
        context.fill(ridge, with: .color(palette.ridge))
        let slope = polygon([(123,98),(212,84),(249,71),(275,78),(314,79),(356,66),
                             (420,60),(420,116),(123,116)])
        let tones = Gradient(stops: [
            .init(color: palette.glow.opacity(0), location: 0),
            .init(color: palette.slope, location: 0.65),
            .init(color: palette.shore, location: 1)
        ])
        context.fill(slope, with: .linearGradient(tones, startPoint: CGPoint(x: 123, y: 72),
                                                  endPoint: CGPoint(x: 420, y: 86)))
    }

    private func evening(_ context: inout GraphicsContext, left: CGFloat) {
        let ridge = polygon([(81,86),(153,70),(177,76),(205,64),(227,66),(243,56),(272,74),
                             (288,68),(309,78),(357,59),(375,65),(420,37),(420,104),(58,104)])
        context.fill(ridge, with: .color(palette.ridge))
        let slope = polygon([(136,94),(179,79),(204,82),(230,76),(239,80),(256,77),(287,89),
                             (309,87),(330,78),(343,79),(380,67),(420,56),(420,102),(113,102)])
        context.fill(slope, with: .color(palette.slope))
        let lake = Path(CGRect(x: left, y: 89, width: 420 - left, height: 46))
        context.fill(lake, with: .linearGradient(Gradient(colors: [palette.water, paper]),
                                                startPoint: CGPoint(x: 0, y: 89), endPoint: CGPoint(x: 0, y: 135)))
        var bank = Path()
        bank.move(to: CGPoint(x: left, y: 73))
        bank.addQuadCurve(to: CGPoint(x: 142, y: 85), control: CGPoint(x: 68, y: 89))
        bank.addQuadCurve(to: CGPoint(x: 270, y: 96), control: CGPoint(x: 216, y: 81))
        bank.addQuadCurve(to: CGPoint(x: 163, y: 106), control: CGPoint(x: 205, y: 97))
        bank.addLine(to: CGPoint(x: left, y: 115))
        bank.closeSubpath()
        bank.move(to: CGPoint(x: 420, y: 68))
        bank.addQuadCurve(to: CGPoint(x: 341, y: 90), control: CGPoint(x: 379, y: 93))
        bank.addQuadCurve(to: CGPoint(x: 420, y: 97), control: CGPoint(x: 379, y: 100))
        bank.closeSubpath()
        context.fill(bank, with: .color(palette.shore))
        let pines: [(CGFloat, CGFloat, CGFloat)] = [(187,70,1.1),(196,77,0.78),(207,72,1.15),(221,80,0.69),
                                                   (229,76,0.95),(365,79,0.64),(375,71,1.1),(388,60,1.4),(400,68,0.86)]
        let tree = polygon([(0,0),(-3,7),(-1.5,6),(-5,13),(-2,12),(-6,19),(6,19),(2,12),(5,13),(1.5,6),(3,7)])
        for (x,y,k) in pines {
            let pose = CGAffineTransform(translationX: x, y: y).scaledBy(x: k, y: k)
            context.fill(tree.applying(pose), with: .color(palette.shore))
        }
        let glints: [(CGFloat, CGFloat, CGFloat)] = [(304,91,26),(309,95,15),(307,99,9),(319,99,9),
                                                    (311,104,12),(316,109,4),(281,95,15),(337,98,12),
                                                    (300,106,7),(320,113,9),(304,116,7)]
        for (i, point) in glints.enumerated() {
            let spark = ScenicMotion.glint(time: time, index: i)
            let color = palette.light.opacity((i < 6 ? 0.84 : 0.5) * spark)
            context.fill(Path(roundedRect: CGRect(x: point.0, y: point.1, width: point.2, height: 1),
                              cornerSize: CGSize(width: 0.5, height: 0.5)), with: .color(color))
        }
    }

    private func paperEdge(_ context: inout GraphicsContext, left: CGFloat, height: CGFloat) {
        var shore = Path()
        shore.move(to: CGPoint(x: left, y: moon ? 89 : 86))
        if moon {
            shore.addCurve(to: CGPoint(x: 188, y: 101), control1: CGPoint(x: 86, y: 88), control2: CGPoint(x: 128, y: 90))
            shore.addCurve(to: CGPoint(x: 326, y: 119), control1: CGPoint(x: 248, y: 112), control2: CGPoint(x: 285, y: 124))
            shore.addCurve(to: CGPoint(x: 420, y: 107), control1: CGPoint(x: 367, y: 114), control2: CGPoint(x: 387, y: 103))
        } else {
            shore.addQuadCurve(to: CGPoint(x: 178, y: 92), control: CGPoint(x: 114, y: 86))
            shore.addQuadCurve(to: CGPoint(x: 281, y: 89), control: CGPoint(x: 242, y: 98))
            shore.addQuadCurve(to: CGPoint(x: 420, y: 82), control: CGPoint(x: 350, y: 74))
        }
        shore.addLine(to: CGPoint(x: 420, y: height))
        shore.addLine(to: CGPoint(x: left, y: height))
        shore.closeSubpath()
        context.fill(shore, with: .color(paper))
    }

    private func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }
}
