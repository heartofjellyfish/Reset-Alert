import UIKit

/// Text is laid out as individual thread-density sprites. Color and point size
/// are independent of the generated artwork.
@MainActor
final class EmbroideryAtlas {
    static let installed: EmbroideryAtlas? = EmbroideryAtlas()

    private struct Metric: Decodable {
        let x: Int
        let y: Int
        let width: Int
        let height: Int
        let capWidth: CGFloat
        let capHeight: CGFloat
        let descent: CGFloat

        var crop: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    }

    private struct Ink {
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let alpha: CGFloat

        init?(_ color: UIColor) {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
        }

        var key: String {
            [red, green, blue, alpha].map { String(Int(($0 * 255).rounded())) }.joined(separator: "-")
        }
    }

    private struct Letter {
        let key: String
        let metric: Metric?
        var advance: CGFloat { metric.map { $0.capWidth + 0.065 } ?? 0.29 }
    }

    private let atlas: CGImage
    private let metrics: [String: Metric]
    private let cache = NSCache<NSString, UIImage>()

    private init?() {
        guard let atlas = UIImage(named: "EmbroideryAtlas")?.cgImage,
              let url = Bundle.main.url(forResource: "EmbroideryMetrics", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let metrics = try? JSONDecoder().decode([String: Metric].self, from: data) else { return nil }
        self.atlas = atlas
        self.metrics = metrics
        cache.countLimit = 192
    }

    func size(of text: String, points: CGFloat, lineHeight: CGFloat) -> CGSize? {
        guard let letters = layout(text) else { return nil }
        let width = advance(letters) * points * 0.73 + 2
        return CGSize(width: ceil(width), height: ceil(lineHeight))
    }

    func render(_ text: String, ink color: UIColor, points: CGFloat, size: CGSize, scale: CGFloat,
                alignment: NSTextAlignment) -> UIImage? {
        guard let ink = Ink(color), let letters = layout(text), size.width > 2, size.height > 0 else { return nil }
        let total = advance(letters)
        let cap = min(points * 0.73, (size.width - 2) / total, size.height * 0.79)
        let baseline = size.height / 2 + cap * 0.39
        let remainder = size.width - total * cap
        let start = alignment == .center ? remainder / 2 : (alignment == .right ? remainder - 1 : 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.interpolationQuality = .high
            var cursor = start
            for letter in letters {
                if let metric = letter.metric, let image = tinted(letter.key, metric: metric, ink: ink) {
                    let rect = CGRect(x: cursor, y: baseline - (metric.capHeight - metric.descent) * cap,
                                      width: metric.capWidth * cap, height: metric.capHeight * cap)
                    image.draw(in: rect)
                }
                cursor += letter.advance * cap
            }
        }
    }

    private func layout(_ text: String) -> [Letter]? {
        var letters: [Letter] = []
        for character in text {
            if character.isWhitespace {
                letters.append(Letter(key: " ", metric: nil))
                continue
            }
            let key = "-−—".contains(character) ? "–" : String(character)
            guard let metric = metrics[key] else { return nil }
            letters.append(Letter(key: key, metric: metric))
        }
        return letters.contains { $0.metric != nil } ? letters : nil
    }

    private func advance(_ letters: [Letter]) -> CGFloat {
        letters.reduce(0) { $0 + $1.advance } - (letters.last?.metric == nil ? 0 : 0.065)
    }

    private func tinted(_ letter: String, metric: Metric, ink: Ink) -> UIImage? {
        let key = (letter + ink.key) as NSString
        if let existing = cache.object(forKey: key) { return existing }
        guard let glyph = atlas.cropping(to: metric.crop),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: glyph.width, height: glyph.height,
                  bitsPerComponent: 8, bytesPerRow: glyph.width * 4, space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let bytes = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return nil }

        bitmap.draw(glyph, in: CGRect(x: 0, y: 0, width: glyph.width, height: glyph.height))
        // A neutral density value drives reflected light from the colored fibers.
        // Keep the same faint highlights when the ink switches to a darker color.
        func pigment(_ base: CGFloat, _ density: CGFloat, _ reflection: CGFloat, _ coverage: CGFloat) -> UInt8 {
            let light = base * (0.44 + 0.90 * density) + (1 - base) * reflection
            return UInt8(min(1, max(0, light)) * coverage * 255)
        }
        for offset in stride(from: 0, to: glyph.width * glyph.height * 4, by: 4) where bytes[offset + 3] > 0 {
            let rawAlpha = CGFloat(bytes[offset + 3])
            let density = CGFloat(bytes[offset]) / rawAlpha
            let sheen = density * density
            let coverage = rawAlpha * ink.alpha / 255
            bytes[offset] = pigment(ink.red, density, sheen * 0.72, coverage)
            bytes[offset + 1] = pigment(ink.green, density, sheen * 0.46, coverage)
            bytes[offset + 2] = pigment(ink.blue, density, sheen * 0.28, coverage)
            bytes[offset + 3] = UInt8(coverage * 255)
        }
        guard let result = bitmap.makeImage() else { return nil }
        let image = UIImage(cgImage: result)
        cache.setObject(image, forKey: key)
        return image
    }
}
