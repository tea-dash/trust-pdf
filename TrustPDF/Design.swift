import SwiftUI

enum Palette {
    static let pink = Color(red: 1, green: 186/255, blue: 1)
    static let ink = Color(red: 0.115, green: 0.089, blue: 0.11)
    static let paper = adaptive(0xFCFAF8, 0x1D191D)
    static let surface = adaptive(0xFFFFFF, 0x282329)
    static let primary = adaptive(0x221E22, 0xFBF7FA)
    static let secondary = adaptive(0x655F65, 0xC2B7C1)
    static let rule = adaptive(0xE2DCDf, 0x4D444C)
    static let soft = adaptive(0xF4EFEE, 0x342D34)
    static let accentInk = adaptive(0x74386F, 0xFFBAFF)
    static let scanCard = adaptive(0xFFF0FF, 0x382737)
    static let searchCard = adaptive(0xF3F1F5, 0x2E2A30)
    static let shortcutButton = adaptive(0xFFDAFF, 0x573753)

    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(uiColor: UIColor { trait in
            let value = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((value >> 16) & 255)/255, green: CGFloat((value >> 8) & 255)/255,
                           blue: CGFloat(value & 255)/255, alpha: 1)
        })
    }
}

struct BrandMark: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 36, y: size.height / 36)
            let dark = Palette.ink
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 36, height: 36), cornerRadius: 10), with: .color(dark))
            func shape(_ points: [CGPoint]) -> Path {
                Path { p in p.addLines(points); p.closeSubpath() }
            }
            ctx.fill(shape([.init(x: 7,y: 12),.init(x: 18,y: 8),.init(x: 18,y: 24),.init(x: 7,y: 28)]), with: .color(Palette.pink))
            ctx.fill(shape([.init(x: 19.5,y: 8),.init(x: 28.5,y: 12),.init(x: 28.5,y: 27),.init(x: 19.5,y: 23)]), with: .color(.white))
            var line = Path()
            line.move(to: .init(x: 22, y: 14)); line.addLine(to: .init(x: 26, y: 16))
            line.move(to: .init(x: 22, y: 17)); line.addLine(to: .init(x: 26, y: 19))
            ctx.stroke(line, with: .color(dark), lineWidth: 1)
        }.accessibilityHidden(true)
    }
}

/// The scanner illustration uses the same ink and pink as the app mark.
struct ScannerDrawing: View {
    var body: some View {
        Canvas { ctx, size in
            let scale = min(size.width / 224, size.height / 198)
            ctx.translateBy(x: (size.width-224*scale)/2, y: (size.height-198*scale)/2)
            ctx.scaleBy(x: scale, y: scale)
            let ink = Palette.ink
            let pale = Color(red: 1, green: 0.89, blue: 0.98)
            let mid = Color(red: 0.90, green: 0.54, blue: 0.86)
            let shadow = Color(red: 0.74, green: 0.38, blue: 0.71)
            func path(_ xy: [(CGFloat, CGFloat)], closed: Bool = true) -> Path {
                Path { p in
                    p.addLines(xy.map { CGPoint(x: $0.0, y: $0.1) })
                    if closed { p.closeSubpath() }
                }
            }
            func face(_ xy: [(CGFloat, CGFloat)], _ color: Color, _ width: CGFloat = 1.6) {
                let p = path(xy)
                ctx.fill(p, with: .color(color))
                ctx.stroke(p, with: .color(ink), style: .init(lineWidth: width, lineJoin: .round))
            }
            func line(_ xy: [(CGFloat, CGFloat)], _ width: CGFloat = 1.2, _ color: Color = Palette.ink) {
                ctx.stroke(path(xy, closed: false), with: .color(color), style: .init(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            // Halftone shadow underneath the flatbed.
            for row in 0..<19 {
                for col in 0..<45 {
                    let x = CGFloat(col) * 4.3 + CGFloat(row % 2) * 2
                    let y = CGFloat(row) * 2.45 + 143
                    let delta = pow((x-118)/96, 2) + pow((y-164)/22, 2)
                    if delta < 1 {
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.05, height: 1.05)), with: .color(ink.opacity(0.49)))
                    }
                }
            }
            face([(9,127),(131,81),(214,118),(91,168)], pale)
            face([(9,127),(91,168),(91,181),(10,141)], mid)
            face([(91,168),(214,118),(213,132),(91,181)], shadow)
            line([(13,135),(88,172)], 0.8)
            line([(95,172),(209,125)], 0.8)
            face([(21,126),(130,86),(193,114),(84,157)], ink)
            face([(29,125),(130,89),(184,113),(84,152)], mid, 0.8)
            face([(38,125),(127,93),(172,113),(84,146)], pale, 0.7)
            for i in 0..<10 {
                let x = CGFloat(i)*5
                line([(112+x,164-x*0.405),(112+x,167-x*0.405)], 0.9)
            }
            face([(177,128),(190,123),(195,125),(182,130)], .white, 0.8)
            // Raised lid, with a lighter padded inner panel.
            face([(14,123),(2,61),(116,17),(131,81)], mid)
            face([(2,61),(6,58),(120,14),(116,17)], pale, 1.2)
            face([(116,17),(120,14),(135,79),(131,81)], shadow)
            face([(20,114),(10,65),(112,26),(124,78)], pale, 1)
            line([(15,67),(110,31),(119,70)], 0.8, shadow)
            // A loose sheet on the glass, with its leading corner turned up.
            face([(44,117),(121,87),(164,105),(166,111),(89,142),(44,121)], .white, 1.15)
            face([(44,117),(121,87),(165,105),(88,136)], .white, 1.1)
            line([(61,116),(84,107)], 2)
            line([(68,119),(115,101)], 1)
            line([(73,121),(127,100)], 1)
            line([(79,124),(111,112)], 1)
            line([(85,127),(124,112)], 1)
        }.accessibilityHidden(true)
    }
}

/// A magnified line of type sits over a folded document in the search empty state.
struct SearchDrawing: View {
    var body: some View {
        Canvas { ctx, size in
            let scale = min(size.width / 150, size.height / 145)
            ctx.translateBy(x: (size.width - 150 * scale) / 2, y: (size.height - 145 * scale) / 2)
            ctx.scaleBy(x: scale, y: scale)
            let ink = Palette.ink
            let lavender = Color(red: 0.77, green: 0.72, blue: 0.92)
            let pale = Color(red: 1, green: 0.94, blue: 1)
            func fill(_ path: Path, _ color: Color, width: CGFloat = 2.2) {
                ctx.fill(path, with: .color(color))
                ctx.stroke(path, with: .color(ink), style: .init(lineWidth: width, lineJoin: .round))
            }
            func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
                Path { p in p.addLines(points.map { .init(x: $0.0, y: $0.1) }); p.closeSubpath() }
            }
            func line(_ points: [(CGFloat, CGFloat)], _ color: Color, _ width: CGFloat) {
                let p = Path { p in p.addLines(points.map { .init(x: $0.0, y: $0.1) }) }
                ctx.stroke(p, with: .color(color), style: .init(lineWidth: width, lineCap: .round, lineJoin: .round))
            }

            ctx.fill(Path(ellipseIn: .init(x: 17, y: 131, width: 108, height: 7)), with: .color(.gray.opacity(0.13)))
            fill(polygon([(71,33),(130,26),(139,100),(79,107)]), lavender)
            fill(polygon([(63,39),(110,44),(122,59),(114,123),(55,115)]), .white)
            fill(polygon([(110,44),(108,58),(122,59)]), Palette.pink, width: 1.6)
            line([(70,83),(107,88)], ink, 1.8)
            line([(68,91),(104,96)], ink, 1.8)
            line([(67,100),(91,103)], ink, 1.8)
            fill(Path { p in
                p.move(to: .init(x: 48, y: 80))
                p.addLine(to: .init(x: 58, y: 86))
                p.addLine(to: .init(x: 33, y: 129))
                p.addQuadCurve(to: .init(x: 22,y: 132), control: .init(x: 28,y: 137))
                p.addQuadCurve(to: .init(x: 20,y: 122), control: .init(x: 16,y: 129))
                p.closeSubpath()
            }, Palette.pink)
            fill(Path(ellipseIn: .init(x: 24,y: 9,width: 82,height: 82)), .white)
            let lens = Path(ellipseIn: .init(x: 30,y: 15,width: 70,height: 70))
            fill(lens, pale, width: 1.7)
            var glass = ctx
            glass.clip(to: lens)
            glass.fill(polygon([(25,63),(61,29),(109,35),(105,93),(34,88)]), with: .color(Palette.pink))
            glass.fill(polygon([(48,47),(85,52),(84,57),(47,52)]), with: .color(ink))
            glass.fill(polygon([(46,58),(93,64),(92,67),(45,61)]), with: .color(ink))
            glass.fill(polygon([(45,68),(72,72),(71,75),(44,71)]), with: .color(ink))
            line([(39,43),(42,37),(47,32)], .white, 3.4)
        }.accessibilityHidden(true)
    }
}

struct FolderDrawing: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width/110, size.height/81)
            ctx.scaleBy(x: s, y: s)
            let ink = Palette.ink
            func polygon(_ points: [(CGFloat,CGFloat)], _ color: Color) {
                let path = Path { p in p.addLines(points.map { .init(x: $0.0, y: $0.1) }); p.closeSubpath() }
                ctx.fill(path, with: .color(color))
                ctx.stroke(path, with: .color(ink), style: .init(lineWidth: 1.5, lineJoin: .round))
            }
            ctx.fill(Path(ellipseIn: .init(x: 12,y: 68,width: 90,height: 7)), with: .color(Palette.primary.opacity(0.08)))
            polygon([(14,30),(36,27),(43,32),(84,27),(88,62),(20,70)], Color(red:0.86,green:0.61,blue:0.83))
            polygon([(28,22),(63,11),(77,47),(40,58)], .white)
            polygon([(40,12),(69,10),(79,18),(80,55),(44,59)], .white)
            polygon([(69,10),(70,20),(79,18)], Palette.pink)
            for i in 0..<3 {
                let y = CGFloat(i)*4
                let path = Path { p in p.move(to: .init(x: 48,y: 26+y)); p.addLine(to: .init(x: 67,y: 24+y)) }
                ctx.stroke(path, with: .color(ink.opacity(0.6)), lineWidth: 1)
            }
            polygon([(20,43),(40,40),(44,35),(94,29),(86,63),(20,71)], Palette.pink)
            polygon([(65,48),(81,46),(80,52),(64,54)], .white)
        }.accessibilityHidden(true)
    }
}
