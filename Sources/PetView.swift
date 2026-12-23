import SwiftUI

/// Kaya is drawn in a 120×120 design space and scaled to fit.
enum KayaRenderer {

    static func draw(_ context: GraphicsContext, size: CGSize, pose: KayaPose) {
        if pose.character != .kaya {
            CharacterRenderer.draw(context, size: size, pose: pose)
            return
        }
        var ctx = context
        let s = min(size.width, size.height) / 120
        ctx.translateBy(x: (size.width - 120 * s) / 2, y: (size.height - 120 * s) / 2)
        ctx.scaleBy(x: s, y: s)

        let t = pose.t
        let mood = pose.mood
        let breatheSpeed = mood == .sleepy ? 1.1 : 2.2
        let breathe = sin(t * breatheSpeed)

        // Hop: two quick bounces
        var lift = 0.0
        if pose.hop > 0 && pose.hop < 1 {
            lift = abs(sin(pose.hop * 2 * .pi)) * 14 * (1 - pose.hop * 0.4)
        }

        // Shadow stays on the ground
        let shW = 52 * (1 - lift / 45)
        ctx.fill(Path(ellipseIn: CGRect(x: 60 - shW / 2, y: 110, width: shW, height: 7)),
                 with: .color(.black.opacity(0.16 - lift / 200)))

        var c = ctx
        c.translateBy(x: 0, y: -lift)

        // Tail
        let tailAngle: Double = {
            switch mood {
            case .alert: return sin(t * 6) * 12
            case .sleepy: return sin(t * 1.0) * 3
            case .happy: return sin(t * 4) * 14
            default: return sin(t * 1.7) * 9
            }
        }()
        let tc = rotated(c, around: CGPoint(x: 80, y: 100), deg: tailAngle)
        let tail = Path { p in
            p.move(to: CGPoint(x: 76, y: 104))
            p.addCurve(to: CGPoint(x: 110, y: 74), control1: CGPoint(x: 96, y: 110), control2: CGPoint(x: 113, y: 96))
            p.addCurve(to: CGPoint(x: 99, y: 56), control1: CGPoint(x: 109, y: 66), control2: CGPoint(x: 104, y: 60))
            p.addCurve(to: CGPoint(x: 78, y: 92), control1: CGPoint(x: 103, y: 72), control2: CGPoint(x: 96, y: 88))
            p.closeSubpath()
        }

        // Head/ear motion (needed by the rim pass too)
        var h = c
        h.translateBy(x: 0, y: breathe * 1.1)
        let twitchCycle = t.truncatingRemainder(dividingBy: 6.7)
        let twitch = twitchCycle < 0.28 ? -12 * sin(twitchCycle / 0.28 * .pi) : 0
        let earDroop = mood == .sleepy ? 7.0 : (mood == .alert ? -4.0 : 0.0)
        let leftEar = rotated(h, around: CGPoint(x: 42, y: 40), deg: -earDroop)
        let rightEar = rotated(h, around: CGPoint(x: 78, y: 40), deg: earDroop + twitch)
        let lPts = (CGPoint(x: 29, y: 50), CGPoint(x: 32, y: 8), CGPoint(x: 57, y: 31))
        let rPts = (CGPoint(x: 91, y: 50), CGPoint(x: 88, y: 8), CGPoint(x: 63, y: 31))
        let body = Path(ellipseIn: CGRect(x: 38, y: 76, width: 44, height: 36))
        let head = Path(ellipseIn: CGRect(x: 26, y: 28, width: 68, height: 58))

        // Sticker rim: a cream halo around the whole silhouette keeps her crisp on dark wallpapers.
        let rim = StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round)
        let rimColor = GraphicsContext.Shading.color(K.paper)
        tc.stroke(tail, with: rimColor, style: rim)
        c.stroke(body, with: rimColor, style: rim)
        for fx in [50.0, 70.0] {
            c.stroke(Path(ellipseIn: CGRect(x: fx - 6.5, y: 106.5, width: 13, height: 7)), with: rimColor, style: rim)
        }
        leftEar.stroke(triangle(lPts), with: rimColor, style: rim)
        rightEar.stroke(triangle(rPts), with: rimColor, style: rim)
        h.stroke(head, with: rimColor, style: rim)

        tc.fill(tail, with: .color(K.fur))
        var tipCtx = tc
        tipCtx.clip(to: tail)
        tipCtx.fill(Path(ellipseIn: CGRect(x: 94, y: 50, width: 22, height: 22)), with: .color(K.cream))
        stroke(tc, tail)

        // Body
        c.fill(body, with: .color(K.fur))
        var belly = c
        belly.clip(to: body)
        belly.fill(Path(ellipseIn: CGRect(x: 47, y: 86, width: 26, height: 28)), with: .color(K.cream))
        stroke(c, body)

        // Feet
        for fx in [50.0, 70.0] {
            let foot = Path(ellipseIn: CGRect(x: fx - 6.5, y: 106.5, width: 13, height: 7))
            c.fill(foot, with: .color(K.cream))
            stroke(c, foot, lw: 1.8)
        }

        // Ears (drawn before the head so the head covers their base)
        ear(leftEar, b1: lPts.0, apex: lPts.1, b2: lPts.2)
        ear(rightEar, b1: rPts.0, apex: rPts.1, b2: rPts.2)

        // Head
        h.fill(head, with: .color(K.fur))
        var maskCtx = h
        maskCtx.clip(to: head)
        let mask = Path { p in
            p.move(to: CGPoint(x: 24, y: 58))
            p.addQuadCurve(to: CGPoint(x: 60, y: 90), control: CGPoint(x: 30, y: 88))
            p.addQuadCurve(to: CGPoint(x: 96, y: 58), control: CGPoint(x: 90, y: 88))
            p.addQuadCurve(to: CGPoint(x: 66, y: 62), control: CGPoint(x: 80, y: 66))
            p.addQuadCurve(to: CGPoint(x: 54, y: 62), control: CGPoint(x: 60, y: 57))
            p.addQuadCurve(to: CGPoint(x: 24, y: 58), control: CGPoint(x: 40, y: 66))
            p.closeSubpath()
        }
        maskCtx.fill(mask, with: .color(K.cream))
        // forehead stripe for a bit of sharpness
        let stripe = Path { p in
            p.move(to: CGPoint(x: 55, y: 29))
            p.addLine(to: CGPoint(x: 60, y: 40))
            p.addLine(to: CGPoint(x: 65, y: 29))
            p.closeSubpath()
        }
        maskCtx.fill(stripe, with: .color(K.furShade))
        stroke(h, head)

        // Collar + tag
        let collar = Path { p in
            p.move(to: CGPoint(x: 43, y: 82))
            p.addQuadCurve(to: CGPoint(x: 77, y: 82), control: CGPoint(x: 60, y: 91))
            p.addLine(to: CGPoint(x: 76, y: 87.5))
            p.addQuadCurve(to: CGPoint(x: 44, y: 87.5), control: CGPoint(x: 60, y: 96))
            p.closeSubpath()
        }
        h.fill(collar, with: .color(K.teal))
        stroke(h, collar, lw: 1.8)
        let tagSwing = rotated(h, around: CGPoint(x: 60, y: 90), deg: sin(t * 2.2 + 1) * 8)
        let tag = Path(ellipseIn: CGRect(x: 56.5, y: 89.5, width: 7, height: 7))
        tagSwing.fill(tag, with: .color(K.gold))
        stroke(tagSwing, tag, lw: 1.5)

        // Blush
        for bx in [37.0, 83.0] {
            h.fill(Path(ellipseIn: CGRect(x: bx - 5, y: 64.5, width: 10, height: 5.5)),
                   with: .color(K.blush.opacity(0.6)))
        }

        // Eyes
        eyes(h, mood: mood, t: t)

        // Nose
        let nose = Path { p in
            p.move(to: CGPoint(x: 56.5, y: 64.5))
            p.addQuadCurve(to: CGPoint(x: 63.5, y: 64.5), control: CGPoint(x: 60, y: 63))
            p.addQuadCurve(to: CGPoint(x: 60, y: 69), control: CGPoint(x: 62.5, y: 68.2))
            p.addQuadCurve(to: CGPoint(x: 56.5, y: 64.5), control: CGPoint(x: 57.5, y: 68.2))
            p.closeSubpath()
        }
        h.fill(nose, with: .color(K.ink))

        // Mouth
        if mood == .happy {
            let m = Path { p in
                p.move(to: CGPoint(x: 55, y: 71))
                p.addQuadCurve(to: CGPoint(x: 65, y: 71), control: CGPoint(x: 60, y: 80))
                p.closeSubpath()
            }
            h.fill(m, with: .color(K.ink))
            var tongue = h
            tongue.clip(to: m)
            tongue.fill(Path(ellipseIn: CGRect(x: 56.5, y: 73.5, width: 7, height: 6)), with: .color(K.blush))
        } else if mood == .alert {
            h.fill(Path(ellipseIn: CGRect(x: 58, y: 71, width: 4, height: 4.5)), with: .color(K.ink))
        } else {
            let m = Path { p in
                p.move(to: CGPoint(x: 55, y: 70.5))
                p.addQuadCurve(to: CGPoint(x: 60, y: 71), control: CGPoint(x: 57.5, y: 74))
                p.addQuadCurve(to: CGPoint(x: 65, y: 70.5), control: CGPoint(x: 62.5, y: 74))
            }
            stroke(h, m, lw: 1.8)
        }

        // Mood overlays
        overlays(h, mood: mood, t: t)

        // Badge
        if pose.badge > 0 {
            let r = CGRect(x: 10, y: 18, width: 20, height: 20)
            c.fill(Path(ellipseIn: r), with: .color(K.coral))
            c.stroke(Path(ellipseIn: r), with: .color(K.ink), lineWidth: 1.8)
            let label = pose.badge > 9 ? "9+" : "\(pose.badge)"
            PetText.draw(c, label, at: CGPoint(x: 20, y: 28), size: pose.badge > 9 ? 9 : 11, color: .white)
        }
    }

    // MARK: parts

    private static func eyes(_ h: GraphicsContext, mood: PetMood, t: Double) {
        let ey = 55.0
        let xs = [46.0, 74.0]
        let blinkCycle = t.truncatingRemainder(dividingBy: 4.3)
        let blinking = blinkCycle < 0.13 || (blinkCycle > 0.3 && blinkCycle < 0.4 && Int(t / 4.3) % 3 == 0)

        for (i, x) in xs.enumerated() {
            let outer: CGFloat = i == 0 ? -1 : 1
            // eyeliner wing — the "sharp" bit
            let wing = Path { p in
                p.move(to: CGPoint(x: x + outer * 5, y: ey - 1.5))
                p.addLine(to: CGPoint(x: x + outer * 9, y: ey - 5.5))
            }

            switch mood {
            case .happy:
                let arc = Path { p in
                    p.move(to: CGPoint(x: x - 5.5, y: ey + 2))
                    p.addQuadCurve(to: CGPoint(x: x + 5.5, y: ey + 2), control: CGPoint(x: x, y: ey - 6))
                }
                stroke(h, arc, lw: 2.6)
            case .sleepy:
                let arc = Path { p in
                    p.move(to: CGPoint(x: x - 5, y: ey + 1))
                    p.addQuadCurve(to: CGPoint(x: x + 5, y: ey + 1), control: CGPoint(x: x, y: ey + 5))
                }
                stroke(h, arc, lw: 2.4)
            default:
                if blinking {
                    let arc = Path { p in
                        p.move(to: CGPoint(x: x - 5, y: ey + 1))
                        p.addQuadCurve(to: CGPoint(x: x + 5, y: ey + 1), control: CGPoint(x: x, y: ey + 3.5))
                    }
                    stroke(h, arc, lw: 2.4)
                } else {
                    let ry: CGFloat = mood == .alert ? 8 : 7
                    let rx: CGFloat = mood == .alert ? 6 : 5.5
                    h.fill(Path(ellipseIn: CGRect(x: x - rx, y: ey - ry, width: rx * 2, height: ry * 2)),
                           with: .color(K.ink))
                    let look: CGPoint = mood == .thinking ? CGPoint(x: 1.2, y: -1.6) : .zero
                    h.fill(Path(ellipseIn: CGRect(x: x + 0.2 + look.x, y: ey - 5 + look.y, width: 4, height: 4)),
                           with: .color(.white))
                    h.fill(Path(ellipseIn: CGRect(x: x - 3 + look.x, y: ey + 2 + look.y, width: 2, height: 2)),
                           with: .color(.white.opacity(0.85)))
                }
            }
            stroke(h, wing, lw: 2.2)
        }
    }

    private static func overlays(_ h: GraphicsContext, mood: PetMood, t: Double) {
        switch mood {
        case .sleepy:
            for i in 0..<2 {
                let phase = (t * 0.45 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                let y = 26 - phase * 18
                let x = 98 + phase * 8 + Double(i) * 2
                PetText.draw(h, "z", at: CGPoint(x: x, y: y), size: 9 + phase * 6, color: K.ink.opacity(1 - phase))
            }
        case .alert:
            let bounce = abs(sin(t * 4)) * 3
            let r = CGRect(x: 96, y: 10 - bounce, width: 16, height: 16)
            h.fill(Path(ellipseIn: r), with: .color(K.gold))
            h.stroke(Path(ellipseIn: r), with: .color(K.ink), lineWidth: 1.8)
            PetText.draw(h, "!", at: CGPoint(x: 104, y: 18 - bounce), size: 11, weight: .black, color: K.ink)
        case .thinking:
            for i in 0..<3 {
                let on = Int(t * 3) % 4 > i
                h.fill(Path(ellipseIn: CGRect(x: 94 + Double(i) * 6.5, y: 20 - Double(i) * 3, width: 4.5, height: 4.5)),
                       with: .color(K.ink.opacity(on ? 0.9 : 0.2)))
            }
        case .happy:
            let tw = (sin(t * 5) + 1) / 2
            sparkle(h, at: CGPoint(x: 100, y: 18), r: 4 + tw * 2)
            sparkle(h, at: CGPoint(x: 18, y: 26), r: 3 + (1 - tw) * 2)
        case .idle:
            break
        }
    }

    private static func sparkle(_ h: GraphicsContext, at c: CGPoint, r: CGFloat) {
        let p = Path { p in
            p.move(to: CGPoint(x: c.x, y: c.y - r))
            p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: c)
            p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: c)
            p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: c)
            p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: c)
        }
        h.fill(p, with: .color(K.gold))
        h.stroke(p, with: .color(K.ink), lineWidth: 1.2)
    }

    private static func ear(_ c: GraphicsContext, b1: CGPoint, apex: CGPoint, b2: CGPoint) {
        let outer = Path { p in
            p.move(to: b1); p.addLine(to: apex); p.addLine(to: b2); p.closeSubpath()
        }
        c.fill(outer, with: .color(K.fur))
        let cen = CGPoint(x: (b1.x + apex.x + b2.x) / 3, y: (b1.y + apex.y + b2.y) / 3)
        let inner = Path { p in
            p.move(to: lerp(b1, cen, 0.45)); p.addLine(to: lerp(apex, cen, 0.38)); p.addLine(to: lerp(b2, cen, 0.45)); p.closeSubpath()
        }
        c.fill(inner, with: .color(K.cream))
        let tip = Path { p in
            p.move(to: apex); p.addLine(to: lerp(apex, b1, 0.3)); p.addLine(to: lerp(apex, b2, 0.3)); p.closeSubpath()
        }
        c.fill(tip, with: .color(K.ink))
        c.stroke(outer, with: .color(K.ink), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .miter))
    }

    // MARK: utils

    private static func triangle(_ p: (CGPoint, CGPoint, CGPoint)) -> Path {
        Path { q in q.move(to: p.0); q.addLine(to: p.1); q.addLine(to: p.2); q.closeSubpath() }
    }

    private static func stroke(_ c: GraphicsContext, _ p: Path, lw: CGFloat = 2.2) {
        c.stroke(p, with: .color(K.ink), style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
    }

    private static func rotated(_ c: GraphicsContext, around p: CGPoint, deg: Double) -> GraphicsContext {
        var c = c
        c.translateBy(x: p.x, y: p.y)
        c.rotate(by: .degrees(deg))
        c.translateBy(x: -p.x, y: -p.y)
        return c
    }

    private static func lerp(_ a: CGPoint, _ b: CGPoint, _ f: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }
}

/// Static Kaya, for settings and icons. Draws the chosen character unless one is given.
struct KayaStill: View {
    var mood: PetMood = .idle
    var t: Double = 1.0
    var character: PetCharacter? = nil
    var body: some View {
        Canvas { ctx, size in
            KayaRenderer.draw(ctx, size: size, pose: KayaPose(t: t, mood: mood, character: character ?? .current))
        }
    }
}

/// Letters on the pet (badge count, "!", "z") as cached outlines, so no text is laid out while she animates.
enum PetText {
    private static let refSize: CGFloat = 11
    private static var cache: [String: Path] = [:]

    /// Draws `s` centred on `at`.
    static func draw(_ ctx: GraphicsContext, _ s: String, at: CGPoint, size: CGFloat,
                     weight: NSFont.Weight = .heavy, color: Color) {
        var c = ctx
        c.translateBy(x: at.x, y: at.y)
        c.scaleBy(x: size / refSize, y: size / refSize)
        c.fill(outline(s, weight), with: .color(color))
    }

    private static func outline(_ s: String, _ weight: NSFont.Weight) -> Path {
        let key = "\(weight.rawValue)|\(s)"
        if let p = cache[key] { return p }
        let system = NSFont.systemFont(ofSize: refSize, weight: weight)
        let font = system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: refSize) } ?? system
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font]))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let out = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n)
            var spots = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &spots)
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let runFont = attrs[kCTFontAttributeName as String] as! CTFont
            for (g, at) in zip(glyphs, spots) {
                // Glyph outlines have y pointing up; the canvas has it pointing down.
                let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: at.x - width / 2, ty: (ascent - descent) / 2 - at.y)
                if let p = CTFontCreatePathForGlyph(runFont, g, nil) { out.addPath(p, transform: flip) }
            }
        }
        let p = Path(out)
        cache[key] = p
        return p
    }
}

/// Whether anyone can see the pet. AppDelegate pauses her while she's hidden or covered, or the screen is locked or off.
@MainActor
final class PetStage: ObservableObject {
    @Published var paused = false
}

/// The live, animated pet. Each frame costs CPU here and in the window server, so she only moves quickly when it shows.
struct PetView: View {
    @ObservedObject var store: BriefingStore
    @ObservedObject var stage: PetStage
    @State private var hopping = false

    private var framesPerSecond: Double {
        if hopping { return 30 }
        if store.voiceMood != nil || store.isLoading { return 20 }
        return store.mood == .sleepy ? 8 : 12
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / framesPerSecond, paused: stage.paused)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                KayaRenderer.draw(ctx, size: size, pose: store.pose(at: t))
            }
        }
        .task(id: store.hopStart) {
            // A hop lasts 1.1 seconds (see BriefingStore.pose).
            let left = store.hopStart + 1.2 - Date().timeIntervalSinceReferenceDate
            guard left > 0 else { return }
            hopping = true
            do { try await Task.sleep(nanoseconds: UInt64(left * 1e9)) } catch { return }   // another hop took over
            hopping = false
        }
    }
}
