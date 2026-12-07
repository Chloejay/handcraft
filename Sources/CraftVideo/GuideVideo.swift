#if canImport(AVFoundation) && canImport(CoreText)
import Foundation
import AVFoundation
import CoreGraphics
import CoreText
import ImageIO
import CraftKnowledge
import CraftAgent

/// What the guide video shows, in order, built only from the agent's plan.
public struct GuideStoryboard: Sendable {
    public enum Scene: Sendable {
        case card(title: String, lines: [String], showsPhoto: Bool, seconds: Double)
        case weave(title: String, layout: WeaveLayout)
    }

    public let title: String
    public let scenes: [Scene]
    public let colours: [String: RGB]

    /// Nil when the agent did not decide to act, so there is nothing truthful to show.
    public init?(result: AgentResult) {
        guard let plan = result.plan else { return nil }
        var scenes: [Scene] = []
        var title = "Your piece"
        for step in plan {
            switch step {
            case .gather(let parts):
                scenes.append(.card(title: "You will need", lines: parts, showsPhoto: true, seconds: 5))
                let caveats = ["This guide was generated from Morrow's craft knowledge. It has not yet been tested with real cord."]
                    + result.safety + ["The atelier background is an AI-generated illustration."]
                scenes.append(.card(title: "Before you start", lines: caveats, showsPhoto: false, seconds: 3 + 2 * Double(caveats.count)))
            case .manual(_, _, let name, let steps):
                scenes.append(.card(title: name, lines: steps, showsPhoto: false, seconds: 3 + 2.2 * Double(steps.count)))
            case .unsupported(_, let name):
                scenes.append(.card(title: name, lines: ["Morrow recognises this part but cannot teach it yet.",
                                                         "Use a ready-made one, or leave it out."], showsPhoto: false, seconds: 4))
            case .weave(let name, let recipe):
                title = name
                scenes.append(.weave(title: name, layout: WeaveLayout(recipe)))
            }
        }
        self.title = title
        self.scenes = scenes
        self.colours = result.cordColours
    }
}

/// Draws any moment of the guide. Deterministic: the same storyboard and time give the same frame.
public final class GuideRenderer {
    public static let width = 720, height = 1280, fps = 30

    let storyboard: GuideStoryboard
    let photo: CGImage?
    let timeline: [(scene: GuideStoryboard.Scene, start: Double, length: Double, steps: [Double])]
    public let duration: Double

    public init(storyboard: GuideStoryboard, photo: CGImage?) {
        self.storyboard = storyboard
        self.photo = photo
        var t = 0.0
        var timeline: [(GuideStoryboard.Scene, Double, Double, [Double])] = []
        for scene in storyboard.scenes {
            switch scene {
            case .card(_, _, _, let seconds):
                timeline.append((scene, t, seconds, []))
                t += seconds
            case .weave(_, let layout):
                // Every repeat is the same moves, so only the first repeat is taught, slowly.
                // The rest is one "repeat" instruction while the body grows to its full length.
                let steps = [Double](repeating: Self.slow.move + Self.slow.hold, count: layout.recipe.stepsPerUnit)
                let repeating = layout.recipe.repeats > 1 ? Self.repeatPhase : 0
                let length = Self.leadIn + steps.reduce(0, +) + repeating + Self.finale
                timeline.append((scene, t, length, steps))
                t += length
            }
        }
        self.timeline = timeline
        duration = t
    }

    static let slow = (move: 2.4, hold: 1.4), leadIn = 1.5, repeatPhase = 6.0, finale = 3.0

    // MARK: Drawing

    public func draw(at time: Double, in ctx: CGContext) {
        let W = Double(Self.width), H = Double(Self.height)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: H)
        ctx.scaleBy(x: 1, y: -1)
        fill(ctx, CGRect(x: 0, y: 0, width: W, height: H), Theme.parchment)
        if let atelier = Theme.atelier {
            // The French atelier study: an illustrated backdrop; all content sits on its paper sheet.
            ctx.saveGState()
            ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)
            ctx.draw(atelier, in: CGRect(x: 0, y: 0, width: W, height: H))
            ctx.restoreGState()
        }
        let entry = timeline.last { time >= $0.start } ?? timeline[0]
        let local = time - entry.start
        switch entry.scene {
        case .card(let title, let lines, let showsPhoto, _): drawCard(ctx, title: title, lines: lines, showsPhoto: showsPhoto)
        case .weave(let title, let layout): drawWeave(ctx, title: title, layout: layout, local: local, steps: entry.steps)
        }
        ctx.restoreGState()
    }

    public func snapshot(at time: Double) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: Self.width, height: Self.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
        draw(at: time, in: ctx)
        return ctx.makeImage()
    }

    /// Progress in steps (2.5 = halfway through the third move) at a time within a weave scene.
    static func progress(local: Double, steps: [Double]) -> Double {
        var t = local - leadIn
        guard t > 0 else { return 0 }
        for (i, length) in steps.enumerated() {
            if t < length { return Double(i) + min(t / slow.move, 1) }
            t -= length
        }
        return Double(steps.count)
    }

    func drawWeave(_ ctx: CGContext, title: String, layout: WeaveLayout, local: Double, steps: [Double]) {
        let recipe = layout.recipe
        let total = Double(recipe.steps.count), perUnit = recipe.stepsPerUnit
        // After the taught repeat, the remaining repeats are drawn quickly while the camera pulls back.
        let elapsed = local - Self.leadIn - steps.reduce(0, +)
        let grow = recipe.repeats > 1 ? min(max(elapsed / (Self.repeatPhase * 0.7), 0), 1) : 1
        let P = elapsed > 0 ? Double(perUnit) + (total - Double(perUnit)) * grow : Self.progress(local: local, steps: steps)
        let current = min(Int(P), recipe.steps.count - 1)
        let group = layout.groups.firstIndex { $0.contains(current) } ?? 0
        let finished = elapsed > (recipe.repeats > 1 ? Self.repeatPhase : 0)
        let repeatingNow = elapsed > 0 && !finished

        let sheet = Theme.sheet
        text(ctx, title, in: CGRect(x: sheet.minX, y: sheet.minY, width: sheet.width, height: 76), font: Theme.serif(30), colour: Theme.forest)
        let sub = finished ? "All \(recipe.repeats) done"
            : repeatingNow ? "Repeat × \(recipe.repeats - 1)"
            : "Move \(current + 1) of \(perUnit)  ·  the only \(recipe.unitName) to learn"
        text(ctx, sub.uppercased(), in: CGRect(x: sheet.minX, y: sheet.minY + 78, width: sheet.width, height: 24), font: Theme.sans(14, bold: true), colour: Theme.sepia)

        // Diagram, with the camera following the band being worked.
        let D = CGRect(x: sheet.minX - 14, y: sheet.minY + 108, width: sheet.width + 28, height: 524)
        let close = min(Double(D.width) / (layout.maxX - layout.minX + 0.9), 170)
        let bandStart = Double(layout.groups[group].first!)
        let ease = group == 0 ? 1 : min(max((P - bandStart) / 0.35, 0), 1)
        var camY = (Double(group) - 1 + 0.5 + ease * ease * (3 - 2 * ease)) * WeaveLayout.bandHeight
        var scale = close, anchorAt = 0.42
        // After the taught repeat, pull back from where it ended to show the whole body.
        if elapsed > 0 {
            let taughtGroup = layout.groups.firstIndex { $0.contains(perUnit - 1) } ?? 0
            camY = (Double(taughtGroup) + 0.5) * WeaveLayout.bandHeight
            let t = min(elapsed / (recipe.repeats > 1 ? Self.repeatPhase * 0.7 : 1.5), 1), k = t * t * (3 - 2 * t)
            let whole = Double(layout.groups.count) * WeaveLayout.bandHeight
            let fit = min(close, Double(D.height) * 0.86 / (whole + 0.4))
            scale = close + (fit - close) * k
            camY += (whole / 2 - camY) * k
            anchorAt += (0.5 - anchorAt) * k
        }
        let originX = Double(D.midX) - (layout.minX + layout.maxX) / 2 * scale
        let originY = Double(D.minY) + Double(D.height) * anchorAt - camY * scale
        func pt(_ p: Point) -> CGPoint { CGPoint(x: originX + p.x * scale, y: originY + p.y * scale) }
        let cordWidth = 0.26 * scale

        ctx.saveGState()
        ctx.clip(to: D)
        // The anchor all cords hang from.
        let anchor = CGRect(x: pt(Point(layout.minX - 0.2, 0)).x, y: originY - 0.18 * scale, width: (layout.maxX - layout.minX + 0.4) * scale, height: 0.2 * scale)
        if anchor.maxY > D.minY {
            ctx.setFillColor(Theme.cognac); ctx.addPath(CGPath(roundedRect: anchor, cornerWidth: 6, cornerHeight: 6, transform: nil)); ctx.fillPath()
        }
        for path in layout.paths where path.group <= group {
            let colour = storyboard.colours[path.cord].map(Theme.cg) ?? Theme.fallback(path.cord, in: recipe)
            stroke(ctx, path.rest.map(pt), colour: colour, width: cordWidth)
            if !path.action.isEmpty, let s = path.step {
                let f = path.group < group ? 1 : min(max(P - Double(s), 0), 1)
                stroke(ctx, Self.trim(path.action, to: f).map(pt), colour: colour, width: cordWidth)
            }
        }
        // Each crossing reached so far: redraw the over cord on top, so the order is exactly the recipe's.
        for mark in layout.crossings where layout.paths[mark.overPath].group <= group && mark.appearsAt <= P + 1e-6 {
            let path = layout.paths[mark.overPath]
            let pts = mark.overPart == .action ? path.action : path.rest
            let colour = storyboard.colours[path.cord].map(Theme.cg) ?? Theme.fallback(path.cord, in: recipe)
            stroke(ctx, Self.slice(pts, around: mark.overArc, half: 0.3).map(pt), colour: colour, width: cordWidth, gap: true)
        }
        // The end being moved, labelled, so a beginner knows which cord to pick up.
        if elapsed <= 0, let path = layout.paths.first(where: { $0.step == current }) {
            let f = min(max(P - Double(current), 0), 1)
            let tip = Self.trim(path.action, to: max(f, 0.001)).last.map(pt) ?? pt(path.rest.last!)
            let r = cordWidth * 0.95
            ctx.setFillColor(Theme.ink); ctx.fillEllipse(in: CGRect(x: tip.x - r, y: tip.y - r, width: 2 * r, height: 2 * r))
            text(ctx, path.cord, in: CGRect(x: tip.x - r, y: tip.y - r * 0.62, width: 2 * r, height: r * 1.3), font: Theme.sans(r * 0.9, bold: true),
                 colour: Theme.parchment, centred: true)
        }
        ctx.restoreGState()

        // Caption: the generated instruction for the move on screen.
        let card = CGRect(x: sheet.minX, y: D.maxY + 14, width: sheet.width, height: sheet.maxY - D.maxY - 44)
        ctx.setStrokeColor(Theme.hairline); ctx.setLineWidth(1)
        ctx.move(to: CGPoint(x: card.minX, y: card.minY)); ctx.addLine(to: CGPoint(x: card.maxX, y: card.minY)); ctx.strokePath()
        let caption = finished ? "Finished the body: \(recipe.repeats) × \(recipe.unitName). Keep the core strands straight and the knots even."
            : repeatingNow ? "Now repeat the same \(recipe.unitName) \(recipe.repeats - 1) more times, \(recipe.repeats) in total. Every one is the same \(perUnit) moves you just learned. Push each knot up snugly against the last."
            : recipe.instruction(at: current) ?? ""
        text(ctx, caption, in: card.insetBy(dx: 0, dy: 16), font: Theme.sans(24), colour: Theme.ink)
        text(ctx, "Schematic of crossing order, not hand motion", in: CGRect(x: sheet.minX, y: sheet.maxY - 22, width: sheet.width, height: 20),
             font: Theme.sans(13), colour: Theme.sepia, centred: true)
    }

    func drawCard(_ ctx: CGContext, title: String, lines: [String], showsPhoto: Bool) {
        let sheet = Theme.sheet
        text(ctx, "ATELIER MORROW  ·  ÉTUDE", in: CGRect(x: sheet.minX, y: sheet.minY, width: sheet.width, height: 22), font: Theme.sans(14, bold: true), colour: Theme.sepia)
        text(ctx, title, in: CGRect(x: sheet.minX, y: sheet.minY + 26, width: sheet.width, height: 96), font: Theme.serif(36), colour: Theme.forest)
        var y = sheet.minY + 128
        if showsPhoto {
            if let photo {
                let box = CGRect(x: sheet.minX, y: y, width: sheet.width, height: 340)
                let s = min(box.width / Double(photo.width), box.height / Double(photo.height))
                let r = CGRect(x: box.midX - Double(photo.width) * s / 2, y: box.minY, width: Double(photo.width) * s, height: Double(photo.height) * s)
                ctx.saveGState()
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: 18, cornerHeight: 18, transform: nil)); ctx.clip()
                ctx.translateBy(x: 0, y: r.maxY + r.minY); ctx.scaleBy(x: 1, y: -1)  // CGImage draws bottom-up
                ctx.draw(photo, in: r)
                ctx.restoreGState()
                y = r.maxY + 24
            }
            let colours = Array(Set(storyboard.colours.values)).sorted { $0.hex < $1.hex }
            for (i, c) in colours.enumerated() {
                let r = CGRect(x: sheet.minX + Double(i) * 64, y: y, width: 48, height: 48)
                ctx.setFillColor(Theme.cg(c)); ctx.fillEllipse(in: r)
            }
            if !colours.isEmpty {
                text(ctx, "Cord colours from your photo", in: CGRect(x: sheet.minX + Double(colours.count) * 64, y: y + 12, width: 400, height: 28),
                     font: Theme.sans(19), colour: Theme.sepia)
                y += 72
            }
        }
        let body = lines.enumerated().map { showsPhoto ? "•  \($1)" : "\($0 + 1).  \($1)" }.joined(separator: "\n")
        text(ctx, body, in: CGRect(x: sheet.minX, y: y + 12, width: sheet.width, height: sheet.maxY - y - 12), font: Theme.sans(showsPhoto ? 21 : 25), colour: Theme.ink, spacing: 16)
    }

    // MARK: Primitives

    static func trim(_ pts: [Point], to fraction: Double) -> [Point] {
        guard pts.count > 1, fraction < 1 else { return pts }
        let arcs = WeaveLayout.arcLengths(pts), goal = arcs.last! * max(fraction, 0)
        var out = [pts[0]]
        for i in 1..<pts.count {
            if arcs[i] >= goal {
                let t = (goal - arcs[i - 1]) / max(arcs[i] - arcs[i - 1], 1e-9)
                out.append(Point(pts[i - 1].x + (pts[i].x - pts[i - 1].x) * t, pts[i - 1].y + (pts[i].y - pts[i - 1].y) * t))
                return out
            }
            out.append(pts[i])
        }
        return out
    }

    static func slice(_ pts: [Point], around arc: Double, half: Double) -> [Point] {
        let arcs = WeaveLayout.arcLengths(pts)
        return pts.indices.filter { abs(arcs[$0] - arc) <= half }.map { pts[$0] }
    }

    func stroke(_ ctx: CGContext, _ pts: [CGPoint], colour: CGColor, width: Double, gap: Bool = false) {
        guard pts.count > 1 else { return }
        let path = CGMutablePath(); path.addLines(between: pts)
        ctx.setLineCap(gap ? .butt : .round); ctx.setLineJoin(.round)
        if gap { ctx.setStrokeColor(Theme.paper); ctx.setLineWidth(width + 10); ctx.addPath(path); ctx.strokePath() }
        ctx.setStrokeColor(Theme.shade(colour)); ctx.setLineWidth(width + 4); ctx.addPath(path); ctx.strokePath()
        ctx.setStrokeColor(colour); ctx.setLineWidth(width); ctx.addPath(path); ctx.strokePath()
        ctx.setStrokeColor(Theme.highlight(colour)); ctx.setLineWidth(max(width * 0.16, 1)); ctx.addPath(path); ctx.strokePath()
    }

    func fill(_ ctx: CGContext, _ rect: CGRect, _ colour: CGColor, radius: Double = 0) {
        ctx.setFillColor(colour)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
    }

    /// Draws wrapped text in a top-left-origin rect of the flipped context.
    func text(_ ctx: CGContext, _ string: String, in rect: CGRect, font: CTFont, colour: CGColor, centred: Bool = false, spacing: Double = 4) {
        var alignment: CTTextAlignment = centred ? .center : .natural
        var lineSpacing = CGFloat(spacing)
        let style = withUnsafePointer(to: &alignment) { a in
            withUnsafePointer(to: &lineSpacing) { s in
                let settings = [CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: a),
                                CTParagraphStyleSetting(spec: .paragraphSpacing, valueSize: MemoryLayout<CGFloat>.size, value: s)]
                return CTParagraphStyleCreate(settings, settings.count)
            }
        }
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style,
        ]
        let framesetter = CTFramesetterCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        ctx.saveGState()
        // Undo the flip locally so CoreText lays out top-down inside the rect.
        ctx.translateBy(x: 0, y: rect.maxY + rect.minY); ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), CGPath(rect: rect, transform: nil), nil)
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()
    }
}

enum Theme {
    static let parchment = CGColor(srgbRed: 0.957, green: 0.937, blue: 0.894, alpha: 1)
    static let vellum = CGColor(srgbRed: 0.984, green: 0.972, blue: 0.944, alpha: 1)
    static let forest = CGColor(srgbRed: 0.169, green: 0.278, blue: 0.224, alpha: 1)
    static let sepia = CGColor(srgbRed: 0.396, green: 0.345, blue: 0.286, alpha: 1)
    static let cognac = CGColor(srgbRed: 0.604, green: 0.365, blue: 0.180, alpha: 1)
    static let ink = CGColor(srgbRed: 0.16, green: 0.14, blue: 0.12, alpha: 1)
    static let hairline = CGColor(srgbRed: 0.396, green: 0.345, blue: 0.286, alpha: 0.35)
    /// Tone of the study sheet in the backdrop, used for the gap that shows a cord passing under another.
    static let paper = atelier == nil ? parchment : CGColor(srgbRed: 0.89, green: 0.80, blue: 0.64, alpha: 1)
    /// Content area: the paper sheet of the backdrop, inset.
    static let sheet = CGRect(x: 66, y: 226, width: 588, height: 860)
    /// Illustrated French atelier backdrop (AI-generated illustration, not a photograph of a real piece).
    static let atelier: CGImage? = Bundle.module.url(forResource: "atelier-study", withExtension: "jpg", subdirectory: "Atelier")
        .flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }

    static func cg(_ c: RGB) -> CGColor { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1) }
    static func shade(_ c: CGColor) -> CGColor { scaled(c, 0.55) }
    static func highlight(_ c: CGColor) -> CGColor {
        let k = c.components ?? [0, 0, 0, 1]
        return CGColor(srgbRed: min(k[0] + 0.25, 1), green: min(k[1] + 0.25, 1), blue: min(k[2] + 0.25, 1), alpha: 0.55)
    }
    static func scaled(_ c: CGColor, _ f: Double) -> CGColor {
        let k = c.components ?? [0, 0, 0, 1]
        return CGColor(srgbRed: k[0] * f, green: k[1] * f, blue: k[2] * f, alpha: 1)
    }
    /// Distinct house colours when the photo gave none.
    static func fallback(_ cord: String, in recipe: WeaveRecipe) -> CGColor {
        let house = [RGB(r: 0.494, g: 0.165, b: 0.231), RGB(r: 0.231, g: 0.376, b: 0.290), RGB(r: 0.690, g: 0.431, b: 0.220), RGB(r: 0.420, g: 0.537, b: 0.639)]
        return cg(house[(recipe.cords.firstIndex { $0.id == cord } ?? 0) % house.count])
    }
    static func serif(_ size: Double) -> CTFont { CTFontCreateWithName("Georgia" as CFString, size, nil) }
    static func sans(_ size: Double, bold: Bool = false) -> CTFont {
        CTFontCreateWithName((bold ? "AvenirNext-DemiBold" : "AvenirNext-Regular") as CFString, size, nil)
    }
}

/// Encodes the guide as an H.264 MP4, frame by frame.
public enum GuideVideoWriter {
    public static func write(_ renderer: GuideRenderer, to url: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws {
        try? FileManager.default.removeItem(at: url)
        let w = GuideRenderer.width, h = GuideRenderer.height
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let frames = Int((renderer.duration * Double(GuideRenderer.fps)).rounded(.up))
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: w, height: h, bitsPerComponent: 8,
                                   bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                renderer.draw(at: Double(frame) / Double(GuideRenderer.fps), in: ctx)
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(GuideRenderer.fps))) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
            if frame % 30 == 0 { progress?(Double(frame) / Double(frames)) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        progress?(1)
    }
}
#endif
