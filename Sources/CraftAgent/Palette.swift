import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// An sRGB colour, written as "#RRGGBB" in observations.
public struct RGB: Equatable, Hashable, Sendable {
    public let r: Double, g: Double, b: Double
    public init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let v = UInt32(digits, radix: 16) else { return nil }
        self.init(r: Double(v >> 16 & 0xFF) / 255, g: Double(v >> 8 & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    public var hex: String {
        String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    func distance(_ o: RGB) -> Double { ((r - o.r) * (r - o.r) + (g - o.g) * (g - o.g) + (b - o.b) * (b - o.b)).squareRoot() }
}

/// Finds the main material colours in a photo, on the device, without any model.
/// The background is estimated from the image border and removed; the rest is clustered.
/// The result is a palette, not an identification: it cannot tell cord from leather or metal.
public enum PaletteExtractor {
    public struct Swatch: Equatable, Sendable {
        public let colour: RGB
        /// Fraction of the non-background pixels.
        public let share: Double
    }

    /// `rgba` holds `width × height` pixels, 4 bytes each, row by row.
    /// Dyed cord stands out by hue: grey highlights, deep shadow and anything sharing the
    /// background's hue (often leather or brass on a warm backdrop) are left out, then the
    /// main hue peaks become the palette.
    public static func extract(rgba: [UInt8], width: Int, height: Int, maxColours: Int = 3) -> [Swatch] {
        var pixels: [(rgb: RGB, h: Double, s: Double, v: Double)] = [], borderHues = [Int](repeating: 0, count: 36)
        let frame = max(1, min(width, height) / 16)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                guard rgba[i + 3] > 127 else { continue }
                let p = RGB(r: Double(rgba[i]) / 255, g: Double(rgba[i + 1]) / 255, b: Double(rgba[i + 2]) / 255)
                let (h, s, v) = hsv(p)
                if x < frame || y < frame || x >= width - frame || y >= height - frame {
                    if s > 0.08 { borderHues[Int(h / 10) % 36] += 1 }
                } else {
                    pixels.append((p, h, s, v))
                }
            }
        }
        let backgroundHue = borderHues.contains { $0 > 0 } ? (Double(borderHues.indices.max { borderHues[$0] < borderHues[$1] }!) + 0.5) * 10 : nil
        let candidates = pixels.filter { p in
            p.s >= 0.25 && p.v >= 0.15 && p.v <= 0.97 && backgroundHue.map { hueDistance(p.h, $0) > 16 } ?? true
        }
        guard !candidates.isEmpty else { return [] }

        // Hue histogram, smoothed, then peaks at least 40° apart.
        var bins = [Double](repeating: 0, count: 36)
        for p in candidates { bins[Int(p.h / 10) % 36] += 1 }
        let smoothed = bins.indices.map { (bins[($0 + 35) % 36] + 2 * bins[$0] + bins[($0 + 1) % 36]) / 4 }
        var peaks: [Double] = []
        for i in smoothed.indices.sorted(by: { smoothed[$0] > smoothed[$1] }) where smoothed[i] > 0 {
            let hue = (Double(i) + 0.5) * 10
            if peaks.allSatisfy({ hueDistance($0, hue) >= 40 }) { peaks.append(hue) }
        }
        let swatches: [Swatch] = peaks.compactMap { peak in
            let members = candidates.filter { hueDistance($0.h, peak) <= 20 }
            guard !members.isEmpty else { return nil }
            // The lit half of the pixels shows the dye; the shadowed half only darkens it.
            let lit = members.sorted { $0.v > $1.v }.prefix(max(members.count / 2, 1))
            let n = Double(lit.count)
            return Swatch(colour: RGB(r: lit.map(\.rgb.r).reduce(0, +) / n, g: lit.map(\.rgb.g).reduce(0, +) / n,
                                      b: lit.map(\.rgb.b).reduce(0, +) / n),
                          share: Double(members.count) / Double(candidates.count))
        }
        return swatches.filter { $0.share >= 0.1 }.sorted { $0.share > $1.share }.prefix(maxColours).map { $0 }
    }

    static func hsv(_ c: RGB) -> (Double, Double, Double) {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == c.r { h = 60 * ((c.g - c.b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == c.g { h = 60 * ((c.b - c.r) / d + 2) }
            else { h = 60 * ((c.r - c.g) / d + 4) }
        }
        return (h < 0 ? h + 360 : h, mx == 0 ? 0 : d / mx, mx)
    }

    static func hueDistance(_ a: Double, _ b: Double) -> Double { let d = abs(a - b).truncatingRemainder(dividingBy: 360); return min(d, 360 - d) }

    #if canImport(CoreGraphics)
    /// Scales the image down to at most `side` pixels on its longer edge and extracts its palette.
    public static func extract(from image: CGImage, side: Int = 96, maxColours: Int = 3) -> [Swatch] {
        let scale = Double(side) / Double(max(image.width, image.height))
        let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drawn ? extract(rgba: bytes, width: w, height: h, maxColours: maxColours) : []
    }
    #endif
}
