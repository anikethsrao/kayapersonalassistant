import SwiftUI

// MARK: - The cast

/// Which character sits on the desktop. Kaya (the fox) is still the assistant's name; the others are skins
/// with their own look and default voice.
enum PetCharacter: String, CaseIterable, Identifiable {
    case kaya, finn, yuzu, clover, lyla, biscuit, chomp, spark, bolt

    var id: String { rawValue }
    static let storageKey = "character"

    static var current: PetCharacter {
        PetCharacter(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .kaya
    }

    var name: String {
        switch self {
        case .kaya: return "Kaya"
        case .finn: return "Finn"
        case .yuzu: return "Yuzu"
        case .clover: return "Clover"
        case .lyla: return "Lyla"
        case .biscuit: return "Biscuit"
        case .chomp: return "Chomp"
        case .spark: return "Spark"
        case .bolt: return "Bolt"
        }
    }

    var kind: String {
        switch self {
        case .kaya: return "Fox"
        case .finn: return "Shark"
        case .yuzu: return "Capybara"
        case .clover: return "Tabby cat"
        case .lyla: return "German shepherd"
        case .biscuit: return "French bulldog"
        case .chomp: return "Alligator"
        case .spark: return "Spark of light"
        case .bolt: return "Robot"
        }
    }

    /// The voice each character speaks with until the user picks another one.
    var defaultVoiceID: String {
        switch self {
        case .kaya: return KokoroVoices.defaultID
        case .finn: return "kokoro:am_echo"
        case .yuzu: return "kokoro:am_michael?speed=0.85&pitch=-1"
        case .clover: return "kokoro:bf_lily?speed=0.95&pitch=1"
        case .lyla: return "kokoro:af_jessica?speed=1.1"
        case .biscuit: return "kokoro:bm_lewis?speed=0.95"
        case .chomp: return "kokoro:am_santa?speed=0.9&pitch=-1"
        case .spark: return "kokoro:af_aoede?speed=1.05&pitch=2"
        case .bolt: return "kokoro:am_echo?fx=robot"
        }
    }

    // MARK: Personality

    /// Who the character is and how it talks, for Hermes and the on-device model.
    var personality: String {
        switch self {
        case .kaya: return "a cheerful, sharp-eyed little fox and lookout. You're warm and quick, with the odd playful, cheeky jab."
        case .finn: return "a sporty, upbeat little shark who hypes the user up like a coach. You talk in short, punchy lines with the occasional ocean pun."
        case .yuzu: return "a deeply calm capybara with a yuzu fruit on your head. You never rush anyone. You speak slowly, softly and reassuringly."
        case .clover: return "a brown tabby cat: dry, sassy and a little aloof, but secretly very fond of the user. You're deadpan, with the occasional \"mrrow\"."
        case .lyla: return "a loyal, eager, protective German shepherd who is always on duty for the user. You're excited and encouraging and celebrate every win."
        case .biscuit: return "a laid-back French bulldog, a gruff little tough guy who works for snacks. You keep it short and buddy-buddy."
        case .chomp: return "a folksy, patient old alligator with an easy drawl. You like gentle teasing, dad jokes and the odd tooth joke."
        case .spark: return "a bright, curious little spark of light, full of ideas. You're bubbly and quick and sometimes ask a fun question."
        case .bolt: return "a small, precise, earnest robot. You talk in literal status reports, give times in the 24-hour clock, and add a \"beep\" here and there."
        }
    }

    /// The note that goes in front of every Hermes or on-device request.
    var persona: String {
        "You are \(name), \(personality) You live on the user's Mac desktop in the Kaya app and help them stay organised. " +
        "Call yourself \(name). The user wakes you by saying \"Hey Kaya\"; that's just the wake word. " +
        "Stay in character with a light touch when giving tasks, dates, times and numbers, and keep those exact. " +
        "Be fuller in character in casual chat. Keep errors and permission problems plain. " +
        "Earlier messages in this conversation may have come from a different character; speak only as \(name) now."
    }

    /// Fixed lines Kaya speaks or shows without asking a model.
    var sample: String {
        switch self {
        case .kaya: return "Hi! I'm Kaya. Two things are due today, and your first meeting is at ten."
        case .finn: return "Hey hey, I'm Finn! Two things due today, first meeting at ten. Let's make waves!"
        case .yuzu: return "Hey... I'm Yuzu. No rush. Two little things today, and a meeting at ten."
        case .clover: return "Mrrow. I'm Clover. Two things are due today, and your meeting's at ten. Don't be late."
        case .lyla: return "Hi! Hi! I'm Lyla! Two things due today and a meeting at ten. I've got your back!"
        case .biscuit: return "Okay, buddy, I'm Biscuit. Two things due today. Meeting at ten. Then snacks."
        case .chomp: return "Well hey there, I'm Chomp. Two things due today, and a meeting at ten."
        case .spark: return "Ooh, hi! I'm Spark! Two things today and a meeting at ten. Quick win first?"
        case .bolt: return "Beep boop! Bolt online. Two tasks due today. First meeting at ten hundred hours."
        }
    }

    var helloNoBackend: String {
        switch self {
        case .kaya: return "Hi, I'm Kaya! Tell me where your tasks live, TickTick or Apple Reminders, and I'll keep watch over them every morning."
        case .bolt: return "Beep! Bolt online. Tell me where your tasks live, TickTick or Apple Reminders, and I'll scan them every morning."
        default: return "Hi, I'm \(name)! Tell me where your tasks live, TickTick or Apple Reminders, and I'll keep watch over them every morning."
        }
    }

    func helloConnect(_ app: String) -> String {
        switch self {
        case .bolt: return "Beep! Bolt online. Connect \(app) and I'll scan your tasks every morning."
        default: return "Hi, I'm \(name)! Connect \(app) and I'll keep watch over your tasks every morning."
        }
    }

    var loading: String {
        switch self {
        case .kaya: return "Hang on, sniffing through your day…"
        case .finn: return "Diving in, one sec…"
        case .yuzu: return "Hmm… let me slowly look at your day…"
        case .clover: return "Fine, I'll look. Hold on…"
        case .lyla: return "On it! Sniffing through your day…"
        case .biscuit: return "Hang on, buddy, checking…"
        case .chomp: return "Hold your horses, takin' a look…"
        case .spark: return "Ooh, let me look!"
        case .bolt: return "Scanning…"
        }
    }

    var checking: String { self == .bolt ? "Scanning…" : "Let me take a look…" }

    var allClear: String {
        switch self {
        case .kaya: return "All clear. Nothing due, nothing booked. Go make something nice."
        case .finn: return "Open water! Nothing due, nothing booked. Go have fun!"
        case .yuzu: return "Nothing due, nothing booked. A perfect day to just float."
        case .clover: return "Nothing due. Nothing booked. I'll be napping."
        case .lyla: return "Nothing due and nothing booked! Wanna play?"
        case .biscuit: return "Nothing due, nothing booked. Snack break all day, buddy."
        case .chomp: return "Not a thing on the list today. Easy livin'."
        case .spark: return "Nothing due, nothing booked! What shall we make?"
        case .bolt: return "Task queue empty. Calendar empty. All systems idle. Beep."
        }
    }

    var allDone: String {
        switch self {
        case .kaya: return "That's everything. Look at you go."
        case .finn: return "Fin-tastic! Clean sweep!"
        case .yuzu: return "All done. Nice. Time to soak."
        case .clover: return "Done? Hm. Acceptable. Very acceptable."
        case .lyla: return "You did it! Best human! Good job!"
        case .biscuit: return "All done. Snack time. You earned it."
        case .chomp: return "Well, would you look at that. All done. Big ol' grin."
        case .spark: return "Everything's done! I'm glowing!"
        case .bolt: return "Task list at zero. Efficiency: excellent. Beep!"
        }
    }

    func overdue(_ n: Int) -> String {
        let one = n == 1
        switch self {
        case .kaya: return one ? "One thing slipped past, let's catch it first." : "\(n) things slipped past, let's catch those first."
        case .finn: return one ? "One got away, let's reel it in first!" : "\(n) got away, let's reel those in first!"
        case .yuzu: return one ? "One thing is a little late. That's okay. Maybe start there." : "\(n) things are a little late. That's okay. Maybe start there."
        case .clover: return one ? "And one from before that we're both pretending not to see." : "And \(n) from before that we're both pretending not to see."
        case .lyla: return one ? "One's overdue, I'm guarding it till you're ready!" : "\(n) are overdue, I'm guarding them till you're ready!"
        case .biscuit: return one ? "One's late. Let's squash it first." : "\(n) are late. Let's squash those first."
        case .chomp: return one ? "And one that got away. Let's take a bite out of it." : "And \(n) that got away. Let's take a bite out of those."
        case .spark: return one ? "One's overdue, let's zap it first!" : "\(n) are overdue, let's zap those first!"
        case .bolt: return one ? "Alert: one task overdue. Recommended action: complete it first." : "Alert: \(n) tasks overdue. Recommended action: complete those first."
        }
    }

    /// Spark and Bolt glow with the user's colour and react to how close the next task is.
    var reactsToDueTimes: Bool { self == .spark || self == .bolt }
}

/// Colour choices for the AI characters, stored as 0xRRGGBB in UserDefaults.
enum CharacterColors {
    static let sparkKey = "sparkColor", boltShellKey = "boltShell", boltLightsKey = "boltLights"
    static let sparkDefault = 0x35D0F5, boltShellDefault = 0xEEF2F7, boltLightsDefault = 0x35D0F5

    static let sparkPresets: [(name: String, color: Int)] = [
        ("Cyan", 0x35D0F5), ("Violet", 0x8F6BFF), ("Mint", 0x46E6A6), ("Pink", 0xFF6FB5), ("Chrome", 0xE8EEF7),
    ]
    static let boltPresets: [(name: String, shell: Int, lights: Int)] = [
        ("Arctic", 0xEEF2F7, 0x35D0F5), ("Graphite", 0x4A5068, 0x35D0F5), ("Sky", 0x4FB6F0, 0x7DF0FF),
        ("Mint", 0x7FDDB8, 0x35D0F5), ("Lilac", 0xB8A6F5, 0xFF8FD8), ("Sunny", 0xFFD45C, 0x35D0F5),
        ("Coral", 0xFF8A7A, 0x7DF0FF), ("Navy", 0x2F3D73, 0x46E6A6),
    ]

    static func read(_ key: String, _ fallback: Int) -> UInt32 {
        let d = UserDefaults.standard
        return UInt32(d.object(forKey: key) == nil ? fallback : d.integer(forKey: key))
    }
    static var spark: UInt32 { read(sparkKey, sparkDefault) }
    static var boltShell: UInt32 { read(boltShellKey, boltShellDefault) }
    static var boltLights: UInt32 { read(boltLightsKey, boltLightsDefault) }
}

/// Static character, for settings and pickers.
struct CharacterStill: View {
    var character: PetCharacter
    var mood: PetMood = .idle
    var t: Double = 1.0
    var body: some View {
        Canvas { ctx, size in
            KayaRenderer.draw(ctx, size: size, pose: KayaPose(t: t, mood: mood, character: character))
        }
    }
}

// MARK: - Drawing kit (a direct port of the preview renderer, same 120×120 coordinates)

typealias Pt = (Double, Double)

/// Path builder that reads like SVG path data: p().M(…).Q(…).Z().path
struct PB {
    var path = Path()
    func M(_ x: Double, _ y: Double) -> PB { var c = self; c.path.move(to: CGPoint(x: x, y: y)); return c }
    func M(_ a: Pt) -> PB { M(a.0, a.1) }
    func L(_ x: Double, _ y: Double) -> PB { var c = self; c.path.addLine(to: CGPoint(x: x, y: y)); return c }
    func L(_ a: Pt) -> PB { L(a.0, a.1) }
    func Q(_ cx: Double, _ cy: Double, _ x: Double, _ y: Double) -> PB {
        var c = self
        c.path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
        return c
    }
    func Q(_ ctl: Pt, _ to: Pt) -> PB { Q(ctl.0, ctl.1, to.0, to.1) }
    func C(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ x: Double, _ y: Double) -> PB {
        var c = self
        c.path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: ax, y: ay), control2: CGPoint(x: bx, y: by))
        return c
    }
    func C(_ a: Pt, _ b: Pt, _ e: Pt) -> PB { C(a.0, a.1, b.0, b.1, e.0, e.1) }
    func Z() -> PB { var c = self; c.path.closeSubpath(); return c }
}

private func p() -> PB { PB() }

private func E(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Path {
    Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h))
}

/// Rounded rect with quadratic corners, like the previews.
private func RR(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path {
    p().M(x + r, y).L(x + w - r, y).Q(x + w, y, x + w, y + r)
        .L(x + w, y + h - r).Q(x + w, y + h, x + w - r, y + h)
        .L(x + r, y + h).Q(x, y + h, x, y + h - r)
        .L(x, y + r).Q(x, y, x + r, y).Z().path
}

private func tri(_ a: Pt, _ b: Pt, _ c: Pt) -> Path { p().M(a).L(b).L(c).Z().path }

private func lerp(_ a: Pt, _ b: Pt, _ f: Double) -> Pt { (a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f) }

private func centroid(_ a: Pt, _ b: Pt, _ c: Pt) -> Pt { ((a.0 + b.0 + c.0) / 3, (a.1 + b.1 + c.1) / 3) }

private func hx(_ v: UInt32) -> Color { Color(hex: v) }

/// One step of an SVG-style transform list. Lists apply left to right, as in SVG.
enum Tf {
    case tr(Double, Double)
    case rot(Double, Double, Double)      // degrees, around (cx, cy)
    case sc(Double, Double)
}

private let INK = K.ink
private let WHITE = Color.white

private struct Pen {
    var c: GraphicsContext

    func fill(_ d: Path, _ col: Color, _ op: Double = 1) {
        c.fill(d, with: .color(op < 1 ? col.opacity(op) : col))
    }
    func stroke(_ d: Path, _ lw: Double = 2.2, _ col: Color = INK, _ op: Double = 1, miter: Bool = false) {
        c.stroke(d, with: .color(op < 1 ? col.opacity(op) : col),
                 style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: miter ? .miter : .round))
    }
    func fs(_ d: Path, _ col: Color, _ lw: Double = 2.2) { fill(d, col); stroke(d, lw) }

    func g(_ tfs: [Tf]) -> Pen {
        var n = c
        for t in tfs {
            switch t {
            case let .tr(x, y): n.translateBy(x: x, y: y)
            case let .rot(deg, cx, cy):
                n.translateBy(x: cx, y: cy); n.rotate(by: .degrees(deg)); n.translateBy(x: -cx, y: -cy)
            case let .sc(x, y): n.scaleBy(x: x, y: y)
            }
        }
        return Pen(c: n)
    }
    func g(_ tfs: Tf...) -> Pen { g(tfs) }

    func clip(_ d: Path, _ body: (Pen) -> Void) {
        var n = c
        n.clip(to: d)
        body(Pen(c: n))
    }

    /// A soft-edged oval filling `rx` × `ry`, faded at the edges. It looks like a blur but is one
    /// gradient fill: real blur filters on every frame were a large part of Kaya's CPU use.
    func glow(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ col: Color, _ op: Double) {
        // Stops follow the long side, so a flat oval (the floor shadow) stays lit out to its ends.
        let r = max(rx, ry), o = r + 3.6
        let ox = rx + (rx < r ? 1.8 : 3.6), oy = ry + (ry < r ? 1.8 : 3.6)
        let g = Gradient(stops: [
            .init(color: col.opacity(op), location: 0),
            .init(color: col.opacity(op * 0.86), location: max(0, r - 2.2) / o),
            .init(color: col.opacity(op * 0.46), location: r / o),
            .init(color: col.opacity(op * 0.14), location: (r + 1.8) / o),
            .init(color: col.opacity(0), location: 1),
        ])
        var n = c
        n.translateBy(x: x, y: y)
        n.scaleBy(x: ox, y: oy)
        n.fill(E(-1, -1, 2, 2), with: .radialGradient(g, center: .zero, startRadius: 0, endRadius: 1))
    }

    func text(_ s: String, _ x: Double, _ y: Double, _ size: Double, _ col: Color, _ weight: NSFont.Weight = .heavy) {
        PetText.draw(c, s, at: CGPoint(x: x, y: y), size: size, weight: weight, color: col)
    }
}

/// A character's silhouettes (for the paper sticker rim) plus its art.
private struct Built {
    var sil: [(Path, [Tf])]
    var art: (Pen) -> Void
    var shadow: ((Pen, Double) -> Void)? = nil     // (pen, lift)
}

// MARK: shared parts

private func breatheY(_ m: PetMood, _ t: Double) -> Double { sin(t * (m == .sleepy ? 1.1 : 2.2)) * 1.1 }

private func tailAngle(_ m: PetMood, _ t: Double, _ k: Double = 1) -> Double {
    let a: Double
    switch m {
    case .alert: a = sin(t * 6) * 12
    case .sleepy: a = sin(t) * 3
    case .happy: a = sin(t * 4) * 14
    default: a = sin(t * 1.7) * 9
    }
    return a * k
}

private func earDroop(_ m: PetMood) -> Double { m == .sleepy ? 7 : (m == .alert ? -4 : 0) }

private func isBlinking(_ t: Double) -> Bool {
    let cyc = t.truncatingRemainder(dividingBy: 4.3)
    return cyc < 0.13 || (cyc > 0.3 && cyc < 0.4 && Int(t / 4.3) % 3 == 0)
}

private func eyes(_ pn: Pen, _ mood: PetMood, _ t: Double, xs: [Double] = [46, 74], ey: Double = 55,
                  wing: Bool = true, scale s: Double = 1) {
    for (i, x) in xs.enumerated() {
        let outer: Double = i == 0 ? -1 : 1
        switch mood {
        case .happy:
            pn.stroke(p().M(x - 5.5 * s, ey + 2 * s).Q(x, ey - 6 * s, x + 5.5 * s, ey + 2 * s).path, 2.6)
        case .sleepy:
            pn.stroke(p().M(x - 5 * s, ey + 1 * s).Q(x, ey + 5 * s, x + 5 * s, ey + 1 * s).path, 2.4)
        default:
            if isBlinking(t) {
                pn.stroke(p().M(x - 5 * s, ey + 1 * s).Q(x, ey + 3.5 * s, x + 5 * s, ey + 1 * s).path, 2.4)
            } else {
                let ry = (mood == .alert ? 8.0 : 7.0) * s, rx = (mood == .alert ? 6.0 : 5.5) * s
                pn.fill(E(x - rx, ey - ry, rx * 2, ry * 2), INK)
                let lx = mood == .thinking ? 1.2 : 0.0, ly = mood == .thinking ? -1.6 : 0.0
                pn.fill(E(x + 0.2 * s + lx, ey - 5 * s + ly, 4 * s, 4 * s), WHITE)
                pn.fill(E(x - 3 * s + lx, ey + 2 * s + ly, 2 * s, 2 * s), WHITE, 0.85)
            }
        }
        if wing {
            pn.stroke(p().M(x + outer * 5 * s, ey - 1.5 * s).L(x + outer * 9 * s, ey - 5.5 * s).path, 2.2)
        }
    }
}

/// Eyes with a coloured iris (Clover, Lyla). Closed-eye arcs use `arc` so they show on dark fur.
private func irisEyes(_ pn: Pen, _ mood: PetMood, _ t: Double, iris: Color, pupilWide: Bool, rim: Color, rimW: Double,
                      arc: Color = INK, rxBase: Double = 5.5) {
    let ey = 55.0
    for x in [46.0, 74.0] {
        if mood == .happy {
            pn.stroke(p().M(x - 5.5, ey + 2).Q(x, ey - 6, x + 5.5, ey + 2).path, 2.6, arc)
        } else if mood == .sleepy || isBlinking(t) {
            let dip = mood == .sleepy ? 5.0 : 3.5
            pn.stroke(p().M(x - 5, ey + 1).Q(x, ey + dip, x + 5, ey + 1).path, 2.4, arc)
        } else {
            let ry = mood == .alert ? 8.0 : 7.0
            let rx = mood == .alert ? rxBase + 0.5 : rxBase
            let lx = mood == .thinking ? 1.2 : 0.0, ly = mood == .thinking ? -1.6 : 0.0
            let ball = E(x - rx, ey - ry, rx * 2, ry * 2)
            pn.fill(ball, iris)
            pn.stroke(ball, rimW, rim)
            if pupilWide {
                pn.fill(E(x - rx * 0.6 + lx, ey - ry * 0.6 + ly, rx * 1.2, ry * 1.2), rim)
                pn.fill(E(x + 0.2 + lx, ey - 5 + ly, 4, 4), WHITE)
            } else {
                pn.fill(E(x - 2.4 + lx, ey - ry * 0.75 + ly, 4.8, ry * 1.5), INK)
                pn.fill(E(x + 0.4 + lx, ey - 5 + ly, 3.6, 3.6), WHITE)
            }
            pn.fill(E(x - 3 + lx, ey + 2 + ly, 2, 2), WHITE, 0.85)
        }
    }
}

private func blush(_ pn: Pen, _ xs: [Double] = [37, 83], _ y: Double = 64.5, _ op: Double = 0.6) {
    for bx in xs { pn.fill(E(bx - 5, y, 10, 5.5), K.blush, op) }
}

/// Mouth centred at (cx, y), where y is the fox's 70.5 baseline.
private func mouth(_ pn: Pen, _ mood: PetMood, _ cx: Double = 60, _ y: Double = 70.5, teeth: Bool = false) {
    let q = pn.g(.tr(cx - 60, y - 70.5))
    switch mood {
    case .happy:
        let m = p().M(55, 71).Q(60, 80, 65, 71).Z().path
        q.fill(m, INK)
        q.clip(m) { $0.fill(E(56.5, 73.5, 7, 6), K.blush) }
        if teeth {
            q.fill(tri((56.2, 71.3), (57.6, 74), (59, 71.6)), WHITE)
            q.fill(tri((61, 71.6), (62.4, 74), (63.8, 71.3)), WHITE)
        }
    case .alert:
        q.fill(E(58, 71, 4, 4.5), INK)
    default:
        q.stroke(p().M(55, 70.5).Q(57.5, 74, 60, 71).Q(62.5, 74, 65, 70.5).path, 1.8)
    }
}

private func sparklePath(_ x: Double, _ y: Double, _ r: Double) -> Path {
    p().M(x, y - r).Q(x, y, x + r, y).Q(x, y, x, y + r).Q(x, y, x - r, y).Q(x, y, x, y - r).path
}

private func sparkle(_ pn: Pen, _ x: Double, _ y: Double, _ r: Double, _ col: Color = K.gold, _ lw: Double = 1.2) {
    let d = sparklePath(x, y, r)
    pn.fill(d, col)
    pn.stroke(d, lw)
}

private func overlays(_ pn: Pen, _ mood: PetMood, _ t: Double) {
    switch mood {
    case .sleepy:
        for i in 0..<2 {
            let ph = (t * 0.45 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
            pn.text("z", 98 + ph * 8 + Double(i) * 2, 26 - ph * 18, 9 + ph * 6, INK.opacity(1 - ph))
        }
    case .alert:
        let b = abs(sin(t * 4)) * 3
        let r = E(96, 10 - b, 16, 16)
        pn.fill(r, K.gold)
        pn.stroke(r, 1.8)
        pn.text("!", 104, 18 - b, 11, INK, .black)
    case .thinking:
        for i in 0..<3 {
            let on = Int(t * 3) % 4 > i
            pn.fill(E(94 + Double(i) * 6.5, 20 - Double(i) * 3, 4.5, 4.5), INK, on ? 0.9 : 0.2)
        }
    case .happy:
        let tw = (sin(t * 5) + 1) / 2
        sparkle(pn, 100, 18, 4 + tw * 2)
        sparkle(pn, 18, 26, 3 + (1 - tw) * 2)
    case .idle:
        break
    }
}

private func badge(_ pn: Pen, _ n: Int) {
    guard n > 0 else { return }
    let r = E(10, 18, 20, 20)
    pn.fill(r, K.coral)
    pn.stroke(r, 1.8)
    pn.text(n > 9 ? "9+" : "\(n)", 20, 28, n > 9 ? 9 : 11, WHITE)
}

private func collar(_ pn: Pen, _ color: Color, t: Double, y: Double = 0, tag: Color = K.gold, bell: Bool = false, w: Double = 0) {
    let d = p().M(43 - w, 82 + y).Q(60, 91 + y, 77 + w, 82 + y).L(76 + w, 87.5 + y)
        .Q(60, 96 + y, 44 - w, 87.5 + y).Z().path
    pn.fill(d, color)
    pn.stroke(d, 1.8)
    let sw = pn.g(.rot(sin(t * 2.2 + 1) * 8, 60, 90 + y))
    let tg = E(56.5, 89.5 + y, 7, 7)
    sw.fill(tg, tag)
    sw.stroke(tg, 1.5)
    if bell { sw.stroke(p().M(57.5, 94 + y).L(62.5, 94 + y).path, 1) }
}

/// A collar-less tag hanging just under the chin.
private func chinTag(_ pn: Pen, _ cx: Double, _ y: Double, _ t: Double, _ col: Color = K.gold) {
    let q = pn.g(.rot(sin(t * 2.2 + 1) * 8, cx, y))
    q.stroke(E(cx - 2.2, y - 1, 4.4, 4.4), 1.4)
    q.fs(E(cx - 3.8, y + 2.6, 7.6, 7.6), col, 1.5)
    q.fill(E(cx - 2.2, y + 3.6, 2.4, 2), WHITE, 0.6)
}

private func feet(_ pn: Pen, _ col: Color, _ xs: [Double] = [50, 70], _ w: Double = 13) {
    for fx in xs { pn.fs(E(fx - w / 2, 106.5, w, 7), col, 1.8) }
}

private func feetSil(_ xs: [Double] = [50, 70], _ w: Double = 13) -> [(Path, [Tf])] {
    xs.map { (E($0 - w / 2, 106.5, w, 7), []) }
}

private func roundEar(_ b1: Pt, _ apex: Pt, _ b2: Pt, _ r: Double = 0.25) -> Path {
    p().M(b1).L(lerp(apex, b1, r)).Q(apex, lerp(apex, b2, r)).L(b2).Z().path
}

private func groundShadow(_ pn: Pen, _ lift: Double, _ w: Double = 52) {
    let sw = w * (1 - lift / 45)
    pn.fill(E(60 - sw / 2, 110, sw, 7), .black, 0.16 - lift / 200)
}

// MARK: - Renderer

enum CharacterRenderer {

    static func draw(_ context: GraphicsContext, size: CGSize, pose: KayaPose) {
        var ctx = context
        let s = min(size.width, size.height) / 120
        ctx.translateBy(x: (size.width - 120 * s) / 2, y: (size.height - 120 * s) / 2)
        ctx.scaleBy(x: s, y: s)
        let pen = Pen(c: ctx)

        var lift = 0.0
        if pose.hop > 0 && pose.hop < 1 {
            lift = abs(sin(pose.hop * 2 * .pi)) * 14 * (1 - pose.hop * 0.4)
        }

        let b: Built
        switch pose.character {
        case .kaya: return
        case .finn: b = shark(pose)
        case .yuzu: b = capybara(pose)
        case .clover: b = cat(pose)
        case .lyla: b = lyla(pose)
        case .biscuit: b = frenchie(pose)
        case .chomp: b = gator(pose)
        case .spark: b = spark(pose)
        case .bolt: b = bolt(pose)
        }

        if let sh = b.shadow { sh(pen, lift) } else { groundShadow(pen, lift) }
        let up = pen.g(.tr(0, -lift))
        for (d, tfs) in b.sil {
            up.g(tfs).c.stroke(d, with: .color(K.paper), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
        }
        b.art(up)
        badge(up, pose.badge)
        overlays(up, pose.mood, pose.t)
    }

    // MARK: Finn the shark

    private static func shark(_ q: KayaPose) -> Built {
        let m = q.mood, t = q.t
        let fur = hx(0x5E93CB), shade = hx(0x447AB3), bellyC = hx(0xEEF5FB)
        let tailT: [Tf] = [.rot(tailAngle(m, t, 0.8), 78, 100)]
        let tail = p().M(74, 100).C(86, 103, 94, 100, 99, 94).C(103, 86, 107, 76, 114, 67).C(114, 79, 112, 88, 108, 96)
            .C(112, 100, 116, 104, 117, 111).C(108, 109, 102, 107, 98, 104).C(90, 110, 82, 112, 74, 110).Z().path
        let hT: [Tf] = [.tr(0, breatheY(m, t))]
        let finAngle: Double = m == .sleepy ? 8 : (m == .alert ? -4 : 0)
        let finT = hT + [.rot(finAngle, 60, 30)]
        let fin = p().M(46, 32).Q(54, 22, 66, 4).Q(64, 18, 74, 32).Z().path
        let body = E(38, 76, 44, 36), head = E(25, 27, 70, 59)
        let flapBase: Double = m == .happy ? 10 : (m == .alert ? 6 : 0)
        let flap = flapBase + (m == .happy ? sin(t * 6) * 6 : 0)
        let lf = p().M(42, 88).Q(30, 96, 26, 106).Q(36, 104, 46, 98).Z().path
        let rf = p().M(78, 88).Q(90, 96, 94, 106).Q(84, 104, 74, 98).Z().path
        let lT: [Tf] = [.rot(flap, 42, 90)], rT: [Tf] = [.rot(-flap, 78, 90)]
        let sil: [(Path, [Tf])] = [(tail, tailT), (lf, lT), (rf, rT), (body, []), (fin, finT), (head, hT)]

        return Built(sil: sil) { pn in
            let tp = pn.g(tailT)
            tp.fill(tail, fur)
            tp.clip(tail) { $0.fill(p().M(70, 107).C(86, 106, 96, 102, 104, 100).L(104, 120).L(70, 120).Z().path, bellyC) }
            tp.stroke(tail)
            pn.g(lT).fs(lf, shade)
            pn.g(rT).fs(rf, shade)
            pn.fill(body, fur)
            pn.clip(body) { $0.fill(E(45, 84, 30, 32), bellyC) }
            pn.stroke(body)

            let fp = pn.g(finT)
            fp.fill(fin, fur)
            fp.clip(fin) { $0.fill(p().M(60, 4).Q(62, 20, 74, 34).L(80, 34).L(80, 0).Z().path, shade) }
            fp.stroke(fin)

            let h = pn.g(hT)
            let belly = p().M(22, 60).Q(40, 68, 60, 64).Q(80, 68, 98, 60).L(98, 92).L(22, 92).Z().path
            h.fill(head, fur)
            h.clip(head) { $0.fill(belly, bellyC) }
            h.stroke(head)
            for (x, sd) in [(31.0, 1.0), (89.0, -1.0)] {
                for i in 0..<3 {
                    let k = Double(i)
                    h.stroke(p().M(x + sd * k * 3.2, 56 + k * 0.5).Q(x + sd * (k * 3.2 - 1.6), 60, x + sd * k * 3.2, 64 - k * 0.5).path,
                             1.6, shade)
                }
            }
            collar(h, hx(0xFF7A59), t: t)
            blush(h, [38, 82], 63)
            eyes(h, m, t, ey: 53)
            h.fill(E(55.5, 61.5, 2.4, 2), INK)
            h.fill(E(62.1, 61.5, 2.4, 2), INK)
            mouth(h, m, 60, 69, teeth: true)
            if m != .happy && m != .alert {
                let fang = tri((62, 69.6), (63, 72), (64, 69.4))
                h.fill(fang, WHITE)
                h.stroke(fang, 1)
            }
        }
    }

    // MARK: Yuzu the capybara

    private static func capybara(_ q: KayaPose) -> Built {
        let m = q.mood, t = q.t
        let fur = hx(0xB47C4E), shade = hx(0x93603A), muzzle = hx(0xD9AB7C), bellyC = hx(0xE6C49A)
        let hT: [Tf] = [.tr(0, breatheY(m, t))]
        let body = E(34, 74, 52, 38)
        let head = p().M(40, 26).Q(60, 22, 80, 26).Q(92, 28, 92, 46).L(94, 70).Q(95, 88, 74, 89).L(46, 89)
            .Q(25, 88, 26, 70).L(28, 46).Q(28, 28, 40, 26).Z().path
        let d = earDroop(m) * 0.6
        let le = E(27, 24, 13, 11), re = E(80, 24, 13, 11)
        let yuzuAngle = sin(t * 1.3) * 4 + (m == .alert ? -6 : 0)
        let yuzuT = hT + [.rot(yuzuAngle, 60, 26)]
        let yuzu = E(51, 9, 18, 16)
        let leT = hT + [.rot(-d, 33, 32)], reT = hT + [.rot(d, 87, 32)]
        let sil: [(Path, [Tf])] = [(body, [])] + feetSil([47, 73], 14) + [(le, leT), (re, reT), (head, hT), (yuzu, yuzuT)]

        return Built(sil: sil) { pn in
            pn.fill(body, fur)
            pn.clip(body) { $0.fill(E(46, 86, 28, 28), bellyC) }
            pn.stroke(body)
            feet(pn, shade, [47, 73], 14)
            chinTag(pn.g(hT), 60, 89, t)

            let l = pn.g(leT)
            l.fs(le, fur); l.fill(E(30.5, 27, 6, 5), shade)
            let r = pn.g(reT)
            r.fs(re, fur); r.fill(E(83.5, 27, 6, 5), shade)

            let h = pn.g(hT)
            let muz = p().M(26, 62).Q(40, 54, 60, 55).Q(80, 54, 94, 62).L(96, 96).L(24, 96).Z().path
            h.fill(head, fur)
            h.clip(head) { c in
                c.fill(muz, muzzle)
                c.fill(E(56, 24, 8, 10), shade)
            }
            h.stroke(head)
            blush(h, [35, 85], 58)
            eyes(h, m, t, ey: 46, wing: false, scale: 0.85)
            h.fill(RR(49, 61, 22, 9, 4.5), INK)
            h.fill(E(52, 63, 5, 3), WHITE, 0.35)
            h.stroke(p().M(60, 70).L(60, 73).path, 1.8)
            mouth(h, m, 60, 75)

            let y = pn.g(yuzuT)
            y.fs(yuzu, hx(0xFFB23F))
            y.fill(E(55, 17, 4, 3), WHITE, 0.6)
            y.fs(p().M(60, 15).Q(66, 8, 71, 11).Q(66, 16, 60, 15).Z().path, hx(0x6CC25A), 1.6)
        }
    }

    // MARK: Clover the tabby

    private static func cat(_ q: KayaPose) -> Built {
        let m = q.mood, t = q.t
        let fur = hx(0x76644F), shade = hx(0x2F2722), cream = hx(0xEDE4D4), pink = hx(0xE9B3A4)
        let noseC = hx(0xE39A92), iris = hx(0xBDB54C), whisker = hx(0xF4EEE4)
        let tailT: [Tf] = [.rot(tailAngle(m, t, 1.1), 80, 102)]
        let tail = p().M(76, 104).C(96, 110, 101, 96, 97, 80).C(94, 68, 99, 58, 107, 60).C(112, 62, 111, 68, 106, 67)
            .C(101, 66, 99, 72, 101, 80).C(105, 100, 96, 116, 78, 110).Z().path
        let hT: [Tf] = [.tr(0, breatheY(m, t))]
        let d = earDroop(m)
        let body = E(38, 76, 44, 36), head = E(25, 29, 70, 58)
        let L: (Pt, Pt, Pt) = ((29, 48), (31, 14), (55, 33)), R: (Pt, Pt, Pt) = ((91, 48), (89, 14), (65, 33))
        let lE = roundEar(L.0, L.1, L.2, 0.22), rE = roundEar(R.0, R.1, R.2, 0.22)
        let lT = hT + [.rot(-d, 42, 40)], rT = hT + [.rot(d, 78, 40)]
        let sil: [(Path, [Tf])] = [(tail, tailT), (body, [])] + feetSil() + [(lE, lT), (rE, rT), (head, hT)]

        return Built(sil: sil) { pn in
            let tp = pn.g(tailT)
            tp.fill(tail, fur)
            tp.clip(tail) { c in
                c.fill(E(99, 54, 16, 16), shade)
                c.stroke(p().M(92, 104).L(98, 98).path, 3, shade)
                c.stroke(p().M(96, 90).L(102, 88).path, 3, shade)
                c.stroke(p().M(95, 76).L(101, 78).path, 3, shade)
            }
            tp.stroke(tail)

            pn.fill(body, fur)
            pn.clip(body) { c in
                for y in [80.0, 88, 96, 104] {
                    c.stroke(p().M(34, y).Q(42, y - 3, 46, y + 2).path, 3, shade)
                    c.stroke(p().M(86, y).Q(78, y - 3, 74, y + 2).path, 3, shade)
                }
                c.fill(E(50, 84, 20, 18), cream, 0.85)
            }
            pn.stroke(body)
            feet(pn, fur)
            for fx in [50.0, 70.0] {
                pn.stroke(p().M(fx - 3, 108).L(fx - 3, 110.5).path, 1.1)
                pn.stroke(p().M(fx + 1, 108).L(fx + 1, 110.5).path, 1.1)
            }

            func earArt(_ e: Path, _ pts: (Pt, Pt, Pt), _ c: Pen) {
                let cen = centroid(pts.0, pts.1, pts.2)
                c.fill(e, fur)
                c.fill(roundEar(lerp(pts.0, cen, 0.45), lerp(pts.1, cen, 0.35), lerp(pts.2, cen, 0.45), 0.3), pink)
                c.stroke(e)
            }
            earArt(lE, L, pn.g(lT))
            earArt(rE, R, pn.g(rT))

            let h = pn.g(hT)
            let muz = p().M(48, 66).Q(48, 60, 54, 60.5).Q(60, 62, 66, 60.5).Q(72, 60, 72, 66).Q(72, 76, 60, 77)
                .Q(48, 76, 48, 66).Z().path
            h.fill(head, fur)
            h.clip(head) { c in
                c.stroke(p().M(60, 29).L(60, 44).path, 3, shade)
                c.stroke(p().M(53, 30).L(55, 41).path, 2.6, shade)
                c.stroke(p().M(67, 30).L(65, 41).path, 2.6, shade)
                c.stroke(p().M(46, 31).L(49, 38).path, 2.4, shade)
                c.stroke(p().M(74, 31).L(71, 38).path, 2.4, shade)
                c.stroke(p().M(36, 57).Q(40, 62, 46, 62).path, 2.2, shade)
                c.stroke(p().M(84, 57).Q(80, 62, 74, 62).path, 2.2, shade)
                c.stroke(p().M(26, 52).L(33, 54).path, 2.6, shade)
                c.stroke(p().M(26, 58).L(32, 59).path, 2.6, shade)
                c.stroke(p().M(94, 52).L(87, 54).path, 2.6, shade)
                c.stroke(p().M(94, 58).L(88, 59).path, 2.6, shade)
                c.fill(muz, cream)
                c.fill(E(46, 70, 28, 18), cream)
            }
            h.stroke(head)
            collar(h, hx(0x3FA86B), t: t, bell: true)
            blush(h, [36, 84], 64)
            irisEyes(h, m, t, iris: iris, pupilWide: false, rim: INK, rimW: 1.6, rxBase: 5.8)
            for sd in [-1.0, 1.0] {
                h.stroke(p().M(60 + sd * 14, 65).L(60 + sd * 26, 62.5).path, 1.3, whisker, 0.9)
                h.stroke(p().M(60 + sd * 14, 68).L(60 + sd * 26, 69).path, 1.3, whisker, 0.9)
            }
            let nose = p().M(57, 64).Q(60, 63, 63, 64).Q(61.5, 67, 60, 67.5).Q(58.5, 67, 57, 64).Z().path
            h.fs(nose, noseC, 1.4)
            mouth(h, m)
        }
    }

    // MARK: Lyla the German shepherd

    private static func lyla(_ q: KayaPose) -> Built {
        let m = q.mood, t = q.t
        let blk = hx(0x2B2630), blk2 = hx(0x3E3641), tan = hx(0xBF7A40), tanL = hx(0xD49A62)
        let inner = hx(0xE8B7A6), eyeC = hx(0x6B4630), pupil = hx(0x120F16)
        let tailT: [Tf] = [.rot(tailAngle(m, t, 1.2), 80, 100)]
        let tail = p().M(76, 104).C(92, 112, 114, 104, 114, 84).Q(118, 78, 113, 74).Q(114, 66, 108, 64).Q(106, 56, 100, 58)
            .C(102, 72, 98, 88, 78, 94).Z().path
        let tilt: Double = -12 + (m == .thinking ? -4 : 0)
        let hT: [Tf] = [.tr(0, breatheY(m, t)), .rot(tilt, 60, 70)]
        let d = earDroop(m) * 1.4
        let body = E(37, 75, 46, 37), head = E(26, 30, 68, 56)
        let L: (Pt, Pt, Pt) = ((29, 50), (27, 5), (55, 32)), R: (Pt, Pt, Pt) = ((91, 50), (93, 5), (65, 32))
        let lE = roundEar(L.0, L.1, L.2, 0.16), rE = roundEar(R.0, R.1, R.2, 0.16)
        let lT = hT + [.rot(-d, 42, 42)], rT = hT + [.rot(d, 78, 42)]
        func fluff(_ s: Double) -> Path {
            let x: Double = s < 0 ? 28 : 92
            return p().M(x, 56).L(x + s * 8, 60).L(x + s * 2, 64).L(x + s * 9, 69).L(x + s * 1, 72)
                .L(x + s * 6, 78).L(x - s * 4, 78).Z().path
        }
        let sil: [(Path, [Tf])] = [(tail, tailT), (body, [])] + feetSil()
            + [(lE, lT), (rE, rT), (head, hT), (fluff(-1), hT), (fluff(1), hT)]

        return Built(sil: sil) { pn in
            let tp = pn.g(tailT)
            tp.fill(tail, blk)
            tp.clip(tail) { $0.fill(p().M(78, 100).C(96, 108, 112, 100, 112, 84).L(120, 120).L(70, 120).Z().path, tan) }
            tp.stroke(tail)

            pn.fill(body, blk)
            pn.clip(body) { c in
                c.fill(E(45, 82, 30, 34), tan)
                c.fill(E(50, 90, 20, 22), tanL)
                c.fill(p().M(57, 92).L(60, 99).L(63, 92).Z().path, hx(0xF2E4D2))
            }
            pn.stroke(body)
            feet(pn, tanL)

            func earArt(_ e: Path, _ pts: (Pt, Pt, Pt), _ c: Pen) {
                let cen = centroid(pts.0, pts.1, pts.2)
                c.fill(e, blk)
                c.fill(roundEar(lerp(pts.0, cen, 0.5), lerp(pts.1, cen, 0.38), lerp(pts.2, cen, 0.5), 0.25), inner)
                c.stroke(e)
            }
            earArt(lE, L, pn.g(lT))
            earArt(rE, R, pn.g(rT))

            let h = pn.g(hT)
            h.fs(fluff(-1), tan, 2)
            h.fs(fluff(1), tan, 2)
            h.fill(head, blk)
            h.clip(head) { c in
                c.fill(E(20, 64, 26, 24), tan)
                c.fill(E(74, 64, 26, 24), tan)
            }
            h.stroke(head)
            for x in [46.0, 74.0] { h.fill(E(x - 8.5, 46, 17, 18), blk2) }
            let muzzle = p().M(46, 66).Q(46, 57, 60, 57).Q(74, 57, 74, 66).Q(74, 77, 60, 77).Q(46, 77, 46, 66).Z().path
            h.fill(muzzle, blk2)
            h.clip(muzzle) { $0.fill(E(42, 68, 36, 18), tan) }
            h.stroke(muzzle, 1.8)
            collar(h, hx(0xB8A6F5), t: t, tag: hx(0xC3C8D0))
            blush(h, [35, 85], 66, 0.5)
            irisEyes(h, m, t, iris: eyeC, pupilWide: true, rim: pupil, rimW: 1.4, arc: tanL)
            h.fill(p().M(53, 60.5).Q(60, 58, 67, 60.5).Q(67, 64.5, 60, 67).Q(53, 64.5, 53, 60.5).Z().path, hx(0x111015))
            h.fill(E(55.5, 60, 4.5, 2.2), WHITE, 0.5)
            h.stroke(p().M(60, 67).L(60, 70).path, 1.6)
            mouth(h, m, 60, 70.5)
        }
    }

    // MARK: Biscuit the French bulldog

    private static func frenchie(_ q: KayaPose) -> Built {
        let m = q.mood, t = q.t
        let fur = hx(0xE4B985), shade = hx(0xC9965F), cream = hx(0xFCEEDB), mask = hx(0x4A3F4C), inner = hx(0xF7A9B6)
        let dark = hx(0x17151F)
        let hT: [Tf] = [.tr(0, breatheY(m, t))]
        let d = earDroop(m) * 1.2
        let body = E(33, 74, 54, 38), head = E(22, 32, 76, 56)
        func batL(_ k: Double = 1, _ ox: Double = 0, _ oy: Double = 0) -> Path {
            func P(_ x: Double, _ y: Double) -> Pt { (ox + (x - ox) * k, oy + (y - oy) * k) }
            return p().M(P(25, 50)).C(P(16, 34), P(14, 16), P(21, 8)).Q(P(26, 3), P(32, 8))
                .C(P(42, 17), P(50, 25), P(56, 34)).Z().path
        }
        let ear = batL()
        let lT = hT + [.rot(-d, 40, 42)]
        let rT = hT + [.rot(d, 80, 42), .tr(120, 0), .sc(-1, 1)]
        let nubT: [Tf] = [.rot(tailAngle(m, t, 1.4), 86, 96)]
        let nub = E(82, 92, 10, 9)
        let sil: [(Path, [Tf])] = [(nub, nubT), (body, [])] + feetSil([46, 74], 14) + [(ear, lT), (ear, rT), (head, hT)]

        return Built(sil: sil) { pn in
            pn.g(nubT).fs(nub, fur)
            pn.fill(body, fur)
            pn.clip(body) { $0.fill(E(45, 84, 30, 30), cream) }
            pn.stroke(body)
            feet(pn, cream, [46, 74], 14)
            let innerEar = batL(0.62, 34, 34)
            for tf in [lT, rT] {
                let c = pn.g(tf)
                c.fill(ear, fur)
                c.fill(innerEar, inner)
                c.stroke(ear)
            }

            let h = pn.g(hT)
            let muz = p().M(40, 64).Q(40, 56, 60, 56).Q(80, 56, 80, 64).Q(80, 80, 60, 81).Q(40, 80, 40, 64).Z().path
            h.fill(head, fur)
            h.clip(head) { c in
                c.fill(E(55, 30, 10, 14), cream)
                c.fill(muz, mask)
            }
            h.stroke(head)
            h.stroke(p().M(53, 44).Q(60, 41, 67, 44).path, 1.6, shade)
            h.stroke(p().M(55, 48).Q(60, 46, 65, 48).path, 1.6, shade)
            collar(h, hx(0xF0503F), t: t, y: 1, w: 5)
            blush(h, [33, 87], 62)
            eyes(h, m, t, xs: [43, 77], ey: 53, wing: false, scale: 1.05)
            h.fill(RR(53, 59, 14, 7, 3.5), dark)
            h.fill(E(55.5, 60, 4, 2), WHITE, 0.35)
            h.stroke(p().M(60, 66).L(60, 69).path, 1.6, dark)
            switch m {
            case .happy:
                let mo = p().M(53, 70).Q(60, 81, 67, 70).Z().path
                h.fill(mo, dark)
                h.clip(mo) { $0.fill(E(55.5, 73.5, 9, 8), K.blush) }
            case .alert:
                h.stroke(p().M(50, 69).Q(55, 74, 60, 69).Q(65, 74, 70, 69).path, 1.8, dark)
                h.fill(E(57.5, 72, 5, 5), dark)
            default:
                h.stroke(p().M(50, 69).Q(55, 74, 60, 69).Q(65, 74, 70, 69).path, 1.8, dark)
            }
        }
    }

    // MARK: Chomp the alligator

    private static func gator(_ q: KayaPose) -> Built {
        let m = q.mood, t = q.t
        let fur = hx(0x5EA155), shade = hx(0x468A3F), bellyC = hx(0xD8EBAE), dark = hx(0x3B7535)
        let tailT: [Tf] = [.rot(tailAngle(m, t, 0.7), 78, 100)]
        let tail = p().M(74, 102).C(92, 110, 108, 104, 116, 86).C(110, 96, 96, 104, 80, 92).Z().path
        let hT: [Tf] = [.tr(0, breatheY(m, t))]
        let body = E(36, 75, 48, 37)
        let up: Double = m == .alert ? -2 : (m == .sleepy ? 2 : 0)
        let head = E(26, 28, 68, 42)
        let lb = E(33, 21 + up, 26, 23), rb = E(61, 21 + up, 26, 23)
        let snout = p().M(42, 44).C(41, 56, 43, 66, 45, 72).Q(48, 81, 60, 81).Q(72, 81, 75, 72).C(77, 66, 79, 56, 78, 44).Z().path
        let open: Double = m == .happy ? 1 : (m == .alert ? 0.5 : 0)
        let sil: [(Path, [Tf])] = [(tail, tailT), (body, [])] + feetSil([49, 71], 14)
            + [(lb, hT), (rb, hT), (head, hT), (snout, hT)]

        return Built(sil: sil) { pn in
            let tp = pn.g(tailT)
            for (x, y) in [(86.0, 99.0), (96, 99), (105, 95), (111, 90)] {
                tp.fs(tri((x - 3, y + 1), (x + 1, y - 5), (x + 4, y - 1)), dark, 1.4)
            }
            tp.fill(tail, fur)
            tp.clip(tail) { $0.fill(p().M(76, 104).C(94, 110, 108, 104, 116, 88).L(120, 120).L(70, 120).Z().path, bellyC) }
            tp.stroke(tail)

            pn.fill(body, fur)
            pn.clip(body) { c in
                c.fill(E(46, 84, 28, 30), bellyC)
                for y in [92.0, 98, 104] { c.stroke(p().M(48, y).Q(60, y + 2, 72, y).path, 1.4, hx(0xB7D28A)) }
            }
            pn.stroke(body)
            feet(pn, shade, [49, 71], 14)
            for fx in [49.0, 71.0] {
                for dx in [-3.0, 0, 3] { pn.stroke(p().M(fx + dx, 108).L(fx + dx, 110.5).path, 1.2) }
            }

            let h = pn.g(hT)
            chinTag(h, 60, 87, t)
            let jy = 6 * open
            let jaw = p().M(46, 70).Q(46, 85 + jy, 60, 86 + jy).Q(74, 85 + jy, 74, 70).Z().path
            h.fill(jaw, bellyC)
            h.stroke(jaw)
            if open > 0 {
                let my = 5 * open
                let mo = p().M(47, 75).Q(49, 83 + my, 60, 84 + my).Q(71, 83 + my, 73, 75).Z().path
                h.fill(mo, INK)
                h.clip(mo) { $0.fill(E(53, 79 + 3 * open, 14, 10), K.blush) }
            }
            // merged outline: thick strokes first, then fills hide the inner seams
            let parts = [lb, rb, head, snout]
            for d in parts { h.stroke(d, 4.4) }
            for d in parts { h.fill(d, fur) }
            h.clip(snout) { $0.fill(p().M(50, 44).Q(60, 42, 70, 44).L(66, 72).Q(60, 74, 54, 72).Z().path, hx(0x6DB062)) }
            for (x, y) in [(57.0, 50.0), (63, 50), (60, 56)] { h.fill(E(x - 1.5, y - 1.2, 3, 2.4), shade) }
            h.fs(E(51, 64, 18, 9), fur, 1.8)
            h.fill(E(53.5, 66.5, 4, 3), dark)
            h.fill(E(62.5, 66.5, 4, 3), dark)
            for y in [58.0, 66.0] {
                let xl: Double = y == 58 ? 41.6 : 43.4
                let xr = 120 - xl
                let tl = tri((xl + 0.6, y), (xl - 3.4, y + 2.4), (xl + 1.1, y + 4.2))
                let tr = tri((xr - 0.6, y), (xr + 3.4, y + 2.4), (xr - 1.1, y + 4.2))
                h.fill(tl, WHITE); h.stroke(tl, 1)
                h.fill(tr, WHITE); h.stroke(tr, 1)
            }
            blush(h, [33, 87], 52)
            eyes(h, m, t, xs: [46, 74], ey: 34 + up, wing: true, scale: 0.9)
        }
    }

    // MARK: AI characters

    static let warm: UInt32 = 0xFFA63D
    static let red: UInt32 = 0xFF4D5E

    /// A base colour with a warm glow rising from the bottom as `heat` goes 0…1.
    private struct Paint {
        let color: UInt32, heat: Double
        var gx = 0.38, gy = 0.3
        var accent: UInt32 { heat > 0.55 ? CharacterRenderer.warm : color }
        var light: Color { hx(CharacterRenderer.mixRGB(accent, 0xFFFFFF, 0.55)) }
        var deep: Color { hx(CharacterRenderer.mixRGB(color, 0x1E1F2E, 0.5)) }

        func gradient(_ d: Path) -> GraphicsContext.Shading {
            let b = d.boundingRect
            let lo = heat > 0 ? CharacterRenderer.warm : color
            let h0 = max(0, heat - 0.12), h1 = min(1, heat + 0.12)
            let g = Gradient(stops: [
                .init(color: hx(lo), location: 0), .init(color: hx(lo), location: h0),
                .init(color: hx(color), location: h1), .init(color: hx(color), location: 1),
            ])
            return .linearGradient(g, startPoint: CGPoint(x: b.midX, y: b.maxY), endPoint: CGPoint(x: b.midX, y: b.minY))
        }

        func shape(_ pn: Pen, _ d: Path) {
            pn.c.fill(d, with: gradient(d))
            let b = d.boundingRect
            let gloss = Gradient(stops: [
                .init(color: .white.opacity(0.65), location: 0), .init(color: .white.opacity(0), location: 0.45),
                .init(color: INK.opacity(0.1), location: 0.8), .init(color: INK.opacity(0.38), location: 1),
            ])
            let center = CGPoint(x: b.minX + b.width * gx, y: b.minY + b.height * gy)
            pn.c.fill(d, with: .radialGradient(gloss, center: center, startRadius: 0,
                                               endRadius: 0.85 * (b.width + b.height) / 2))
        }
    }

    private static func mixRGB(_ a: UInt32, _ b: UInt32, _ f: Double) -> UInt32 {
        func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) }
        func mix(_ s: UInt32) -> UInt32 { UInt32((ch(a, s) + (ch(b, s) - ch(a, s)) * f).rounded()) << s }
        return mix(16) | mix(8) | mix(0)
    }

    private static func hover(_ P: Paint, _ w: Double) -> (Pen, Double) -> Void {
        { pn, lift in
            let k = 1 - lift / 45
            pn.glow(60, 112, w * k / 2, 4, hx(P.accent), 0.35)
            pn.fill(E(60 - w * 0.38 * k, 110, w * 0.76 * k, 6), .black, 0.16)
        }
    }

    private static func glowDot(_ pn: Pen, _ P: Paint, _ x: Double, _ y: Double, _ r: Double, _ op: Double = 1) {
        pn.glow(x, y, r * 2, r * 2, P.light, 0.6 * op)
        pn.fill(E(x - r, y - r, r * 2, r * 2), WHITE, op)
    }

    /// The pose colours for Spark / Bolt: overdue turns them red, an upcoming task warms them.
    private static func taskState(_ q: KayaPose, base: UInt32) -> (color: UInt32, heat: Double) {
        if q.overdue { return (red, 0) }
        return (base, q.heat)
    }

    // MARK: Spark

    private static func spark(_ q: KayaPose) -> Built {
        let m = q.mood, t = q.t
        let st = taskState(q, base: q.sparkColor)
        let P = Paint(color: st.color, heat: st.heat, gx: 0.4, gy: 0.32)
        let bob = sin(t * 2) * 1.6 - 2
        let spin = m == .thinking ? sin(t * 1.5) * 0.14 : sin(t * 0.8) * 0.05
        let R: Double = m == .alert ? 47 : (m == .sleepy ? 41 : 44)
        let dc: Double = m == .sleepy ? 19 : 17
        let cx = 60.0, cy = 58.0
        func tip(_ k: Int) -> Pt {
            let an = spin + Double(k) * .pi / 2 - .pi / 2
            return (cx + R * cos(an), cy + R * sin(an))
        }
        func ctl(_ k: Int) -> Pt {
            let an = spin + Double(k) * .pi / 2 - .pi / 4
            return (cx + dc * cos(an), cy + dc * sin(an))
        }
        var b = p().M(tip(0))
        for k in 0..<4 { b = b.Q(ctl(k), tip(k + 1)) }
        let body = b.Z().path

        return Built(sil: [], art: { pn in
            let a = pn.g(.tr(0, bob))
            a.c.stroke(body, with: .color(K.paper), style: StrokeStyle(lineWidth: 19, lineJoin: .round))
            a.c.stroke(body, with: .color(INK), style: StrokeStyle(lineWidth: 12.4, lineJoin: .round))
            a.c.stroke(body, with: P.gradient(body), style: StrokeStyle(lineWidth: 8, lineJoin: .round))
            P.shape(a, body)
            a.clip(body) { c in
                c.glow(60, 58, 20, 20, WHITE, m == .sleepy ? 0.2 : 0.4)
                c.fill(E(52, 18, 10, 18), WHITE, 0.45)
            }
            blush(a, [43, 77], 62.5)
            eyes(a, m, t, xs: [50, 70], ey: 55, wing: false, scale: 0.95)
            mouth(a, m, 60, 66.5)
            if m != .sleepy {
                let twk = (sin(t * 3) + 1) / 2
                sparkle(a, 24, 26 + sin(t * 2.4) * 2, 4 + twk * 2, P.light, 1.1)
                sparkle(a, 96, 92 + cos(t * 2) * 2, 3.5 + (1 - twk) * 2, P.light, 1.1)
            }
        }, shadow: hover(P, 40))
    }

    // MARK: Bolt

    private static func bolt(_ q: KayaPose) -> Built {
        let m = q.mood, t = q.t
        let st = taskState(q, base: q.boltLights)
        // The shell stays the user's colour; the lights (screen, antenna, ears, chest) show task state.
        let glow: UInt32 = st.heat <= 0 ? st.color : (st.heat < 0.5 ? 0xFFD45C : warm)
        let P = Paint(color: glow, heat: 0)
        let B = Paint(color: q.boltShell, heat: 0)
        let earC = hx(P.accent)
        let screen = hx(0x141826)
        let br = sin(t * (m == .sleepy ? 1.1 : 2.2)) * 1
        let head = RR(24, 24, 72, 54, 18), body = RR(41, 78, 38, 28, 11)
        let ant = E(54, 5 + br, 12, 12)
        let hT: [Tf] = [.tr(0, br)] + (m == .thinking ? [.rot(-6, 60, 70)] : [])
        func arm(_ s: Double) -> Path {
            p().M(60 + s * 19, 86).Q(60 + s * 28, 88, 60 + s * 27, 97).Q(60 + s * 25, 101, 60 + s * 21, 97).Z().path
        }
        let wave: Double = m == .happy ? -40 + sin(t * 7) * 12 : 0
        let armT: [Tf] = [.rot(-wave, 78, 88)]
        let sil: [(Path, [Tf])] = [(body, []), (arm(-1), []), (arm(1), armT), (head, hT), (ant, hT)]

        return Built(sil: sil, art: { pn in
            pn.fs(E(45, 102, 12, 8), B.deep, 1.8)
            pn.fs(E(63, 102, 12, 8), B.deep, 1.8)
            let ra = pn.g(armT)
            B.shape(ra, arm(1)); ra.stroke(arm(1))
            B.shape(pn, arm(-1)); pn.stroke(arm(-1))
            B.shape(pn, body); pn.stroke(body)
            pn.fill(E(55, 86, 10, 10), screen)
            pn.stroke(E(55, 86, 10, 10), 1.6)
            glowDot(pn, P, 60, 91, 2.4)

            let h = pn.g(hT)
            h.stroke(p().M(60, 24).L(60, 14 + br).path, 2.2)
            h.fill(ant, P.light)
            h.stroke(ant, 2)
            h.glow(60, 11 + br, 6, 6, P.light, 0.8)
            h.fs(E(18, 44, 9, 14), earC, 1.8)
            h.fs(E(93, 44, 9, 14), earC, 1.8)
            B.shape(h, head); h.stroke(head)
            let scr = RR(32, 32, 56, 38, 12)
            h.fill(scr, screen)
            h.stroke(scr, 1.8)
            h.clip(scr) { $0.fill(E(28, 26, 44, 14), WHITE, 0.08) }
            ledFace(h, P, m, t, 60, 48, 12, glow: true)
            ledFace(h, P, m, t, 60, 48, 12)
        }, shadow: hover(P, 46))
    }

    /// The lit face. With `glow`, draws only the soft halo around it (stacked see-through outlines, see Pen.glow).
    private static func ledFace(_ pn: Pen, _ P: Paint, _ mood: PetMood, _ t: Double,
                                _ cx: Double, _ ey: Double, _ sp: Double, glow: Bool = false) {
        let L = P.light
        func line(_ d: Path, _ w: Double, _ col: Color) {
            pn.c.stroke(d, with: .color(col), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
        }
        func halo(_ d: Path, _ w: Double) {
            for (spread, op) in [(2.8, 0.05), (2.0, 0.07), (1.2, 0.1), (0.5, 0.12)] { line(d, w + spread * 2, L.opacity(op)) }
        }
        func gl(_ d: Path, _ w: Double = 2.6) { if glow { halo(d, w) } else { line(d, w, L) } }
        func lit(_ d: Path) { if glow { halo(d, 0) } else { pn.fill(d, L) } }
        for x in [cx - sp, cx + sp] {
            switch mood {
            case .happy: gl(p().M(x - 4.5, ey + 2).Q(x, ey - 5, x + 4.5, ey + 2).path)
            case .sleepy: gl(p().M(x - 4.5, ey + 1).L(x + 4.5, ey + 1).path, 2.2)
            default:
                if isBlinking(t) {
                    gl(p().M(x - 4, ey + 1).L(x + 4, ey + 1).path, 2.2)
                } else {
                    let b = mood == .alert ? 1.25 : 1.0
                    let dx = mood == .thinking ? 1.5 : 0.0, dy = mood == .thinking ? -1.5 : 0.0
                    lit(RR(x - 3.2 * b + dx, ey - 5 * b + dy, 6.4 * b, 10 * b, 3.2 * b))
                }
            }
        }
        let my = ey + 9
        switch mood {
        case .happy: gl(p().M(cx - 4, my - 0.5).Q(cx, my + 3, cx + 4, my - 0.5).path, 2)
        case .alert: lit(E(cx - 2, my - 2, 4, 4))
        case .sleepy: break
        default: gl(p().M(cx - 3, my).Q(cx, my + 2, cx + 3, my).path, 1.8)
        }
        if glow { return }
        pn.fill(RR(cx - sp - 10, my - 2.5, 5, 2.4, 1.2), K.blush, 0.8)
        pn.fill(RR(cx + sp + 5, my - 2.5, 5, 2.4, 1.2), K.blush, 0.8)
    }
}
