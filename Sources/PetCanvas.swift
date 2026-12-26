import AppKit
import Combine
import SwiftUI

/// The few drawing calls the characters use, with SwiftUI GraphicsContext's names and value semantics
/// (copy it, move or clip the copy, and the original is untouched), but drawn with Core Graphics.
/// SwiftUI's Canvas leaves about one internal timer behind per frame for as long as it keeps animating.
struct PetCanvas {
    enum Shading {
        case color(Color)
        case linearGradient(Gradient, startPoint: CGPoint, endPoint: CGPoint)
        case radialGradient(Gradient, center: CGPoint, startRadius: CGFloat, endRadius: CGFloat)
    }

    private let cg: CGContext
    private var transform = CGAffineTransform.identity
    private var clips: [CGPath] = []        // in the context's own coordinates

    /// `cg` must have y pointing down.
    init(_ cg: CGContext) { self.cg = cg }

    mutating func translateBy(x: CGFloat, y: CGFloat) { transform = transform.translatedBy(x: x, y: y) }
    mutating func scaleBy(x: CGFloat, y: CGFloat) { transform = transform.scaledBy(x: x, y: y) }
    mutating func rotate(by angle: Angle) { transform = transform.rotated(by: CGFloat(angle.radians)) }
    mutating func clip(to path: Path) { clips.append(path.applying(transform).cgPath) }

    func fill(_ path: Path, with shading: Shading) {
        paint(shading, path: path) { cg.fillPath() }
    }

    func stroke(_ path: Path, with shading: Shading, lineWidth: CGFloat) {
        stroke(path, with: shading, style: StrokeStyle(lineWidth: lineWidth))
    }

    func stroke(_ path: Path, with shading: Shading, style: StrokeStyle) {
        paint(shading, path: path, setUp: {
            cg.setLineWidth(style.lineWidth)
            cg.setLineCap(style.lineCap)
            cg.setLineJoin(style.lineJoin)
            cg.setMiterLimit(style.miterLimit)
        }, outline: { cg.replacePathWithStrokedPath() }) { cg.strokePath() }
    }

    /// Plain colours go through `flat`. Gradients are clipped to the shape (its `outline`, for strokes).
    private func paint(_ shading: Shading, path: Path, setUp: () -> Void = {}, outline: () -> Void = {}, flat: () -> Void) {
        guard !path.isEmpty else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        for c in clips { cg.addPath(c); cg.clip() }
        cg.concatenate(transform)
        setUp()
        cg.addPath(path.cgPath)
        let ends: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        switch shading {
        case .color(let color):
            let c = Self.cgColor(color)
            cg.setFillColor(c)
            cg.setStrokeColor(c)
            flat()
        case let .linearGradient(g, startPoint, endPoint):
            guard let gradient = Self.cgGradient(g) else { return }
            outline()
            cg.clip()
            cg.drawLinearGradient(gradient, start: startPoint, end: endPoint, options: ends)
        case let .radialGradient(g, center, startRadius, endRadius):
            guard let gradient = Self.cgGradient(g) else { return }
            outline()
            cg.clip()
            cg.drawRadialGradient(gradient, startCenter: center, startRadius: startRadius,
                                  endCenter: center, endRadius: endRadius, options: ends)
        }
    }

    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static var colors: [Color: CGColor] = [:]

    private static func cgColor(_ color: Color) -> CGColor {
        if let c = colors[color] { return c }
        let c = NSColor(color).usingColorSpace(.sRGB)?.cgColor ?? NSColor.black.cgColor
        if colors.count > 300 { colors.removeAll() }      // fading letters make a new colour every frame
        colors[color] = c
        return c
    }

    private static func cgGradient(_ g: Gradient) -> CGGradient? {
        // Core Graphics can paint the end black when a stop is repeated there (Spark, with nothing due), so drop repeats.
        var stops: [Gradient.Stop] = []
        for s in g.stops where s != stops.last { stops.append(s) }
        return CGGradient(colorsSpace: space, colors: stops.map { cgColor($0.color) } as CFArray,
                          locations: stops.map(\.location))
    }
}

/// The live, animated pet: a plain layer given a new picture a few times a second.
/// Each frame costs CPU here and in the window server, so she only moves quickly when it shows.
@MainActor
final class PetView: NSView {
    private let store: BriefingStore
    private var timer: Timer?
    private var hopWatch: AnyCancellable?

    /// Set while nobody can see her.
    var paused = false {
        didSet {
            guard paused != oldValue else { return }
            if paused { timer?.invalidate(); timer = nil } else { tick() }
        }
    }

    init(store: BriefingStore, frame: NSRect) {
        self.store = store
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        // Start a hop straight away rather than at the next slow frame. (The value is published just before it's set.)
        hopWatch = store.$hopStart.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.tick() }
        }
        tick()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); drawFrame() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); drawFrame() }

    private var framesPerSecond: Double {
        let sinceHop = Date().timeIntervalSinceReferenceDate - store.hopStart
        if sinceHop >= 0 && sinceHop < 1.2 { return 30 }       // a hop lasts 1.1 seconds (see BriefingStore.pose)
        if store.voiceMood != nil || store.isLoading { return 20 }
        return store.mood == .sleepy ? 8 : 12
    }

    /// Draws a frame, and keeps the timer at the speed this moment needs.
    private func tick() {
        guard !paused else { return }
        drawFrame()
        let interval = 1 / framesPerSecond
        if let timer, timer.isValid, abs(timer.timeInterval - interval) < 0.0001 { return }
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = interval * 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func drawFrame() {
        let scale = window?.backingScaleFactor ?? 2
        let w = Int((bounds.width * scale).rounded()), h = Int((bounds.height * scale).rounded())
        guard w > 0, h > 0, let layer,
              let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: PetCanvas.space,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return }
        cg.translateBy(x: 0, y: CGFloat(h))
        cg.scaleBy(x: scale, y: -scale)
        KayaRenderer.draw(PetCanvas(cg), size: bounds.size, pose: store.pose(at: Date().timeIntervalSinceReferenceDate))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contentsScale = scale
        layer.contents = cg.makeImage()
        CATransaction.commit()
    }
}
