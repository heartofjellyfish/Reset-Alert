import SwiftUI

struct StitchedLabel: UIViewRepresentable {
    let value: String
    let points: CGFloat
    let color: UIColor
    let style: UIFontDescriptor.SystemDesign
    let weight: UIFont.Weight
    let lineLimit: Int?
    let alignment: NSTextAlignment
    let raised: Bool

    func makeUIView(context: Context) -> SatinLabel {
        let label = SatinLabel()
        label.backgroundColor = .clear
        label.isOpaque = false
        label.isAccessibilityElement = false
        return label
    }

    func updateUIView(_ label: SatinLabel, context: Context) {
        let base = UIFont.systemFont(ofSize: points, weight: weight)
        let font = base.fontDescriptor.withDesign(style).map { UIFont(descriptor: $0, size: points) } ?? base
        if label.text != value || label.font != font || label.textColor != color ||
            label.textAlignment != alignment || label.numberOfLines != (lineLimit ?? 0) || label.raised != raised {
            label.clearStitch()
            label.raised = raised
            label.text = value
            label.font = font
            label.textColor = color
            label.textAlignment = alignment
            label.numberOfLines = lineLimit ?? 0
            label.lineBreakMode = lineLimit == 1 ? .byClipping : (lineLimit == nil ? .byWordWrapping : .byTruncatingTail)
            label.adjustsFontSizeToFitWidth = lineLimit == 1
            label.minimumScaleFactor = 0.52
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SatinLabel, context: Context) -> CGSize? {
        let proposed = CGSize(width: proposal.width ?? .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        let size = (raised && lineLimit == 1
            ? EmbroideryAtlas.installed?.size(of: value, points: points, lineHeight: uiView.font.lineHeight)
            : nil) ?? uiView.sizeThatFits(proposed)
        return CGSize(width: ceil(min(size.width, proposed.width)), height: ceil(size.height))
    }
}

final class SatinLabel: UILabel {
    var raised = false
    private var stitched: UIImage?
    private var stitchedSize: CGSize = .zero

    func clearStitch() {
        stitched = nil
        setNeedsDisplay()
    }

    override func drawText(in rect: CGRect) {
        if stitched == nil || stitchedSize != rect.size {
            guard rect.width > 0, rect.height > 0 else { return }
            let format = UIGraphicsImageRendererFormat.preferred()
            format.scale = contentScaleFactor
            if raised, numberOfLines == 1, let text,
               let atlasText = EmbroideryAtlas.installed?.render(text, ink: textColor, points: font.pointSize,
                   size: rect.size, scale: contentScaleFactor, alignment: textAlignment) {
                stitched = atlasText
            } else {
                let image = UIGraphicsImageRenderer(size: rect.size, format: format).image { _ in
                    super.drawText(in: CGRect(origin: .zero, size: rect.size))
                }
                stitched = raised ? SatinEmbroidery.render(over: image, pointSize: font.pointSize) : shade(image)
            }
            stitchedSize = rect.size
        }
        stitched?.draw(in: rect)
    }

    private func shade(_ image: UIImage) -> UIImage {
        guard let source = image.cgImage, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: source.width, height: source.height,
                  bitsPerComponent: 8, bytesPerRow: source.width * 4, space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { return image }
        let width = source.width, height = source.height
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return image }

        // Trace the nearest glyph contours using differences in the antialiased
        // text mask. The strongest nearby edge chooses the direction of the floss.
        let reach = max(2, min(13, Int(font.pointSize * image.scale * 0.075)))
        let pitch = max(2.5, min(9.5, Double(font.pointSize * image.scale * 0.050)))
        let amplitude = font.pointSize >= 24 ? 118.0 : 63.0
        for y in 0..<height {
            let row = y * width * 4
            let above = max(0, y - reach) * width * 4
            let below = min(height - 1, y + reach) * width * 4
            for x in 0..<width {
                let channel = x * 4
                let offset = row + channel
                let alpha = Double(bytes[offset + 3])
                if alpha < 8 { continue }
                let left = row + max(0, x - reach) * 4 + 3
                let right = row + min(width - 1, x + reach) * 4 + 3
                let dx = Double(bytes[right]) - Double(bytes[left])
                let dy = Double(bytes[below + channel + 3]) - Double(bytes[above + channel + 3])
                let gradient = dx * dx + dy * dy
                let weight = gradient > 1600 ? dx * dx / gradient : 0.62
                let u = Double(x) / pitch, v = Double(y) / pitch

                let horizontal = ridge(v + 0.26 * u + 0.09 * sin(u * 1.8))
                let vertical = ridge(u - 0.23 * v + 0.09 * sin(v * 1.8))
                let tint = (horizontal * weight + vertical * (1 - weight)) * amplitude * alpha / 255
                bytes[offset] = channelValue(bytes[offset], tint, alpha)
                bytes[offset + 1] = channelValue(bytes[offset + 1], 0.56 * tint, alpha)
                bytes[offset + 2] = channelValue(bytes[offset + 2], 0.30 * tint, alpha)
            }
        }
        guard let shaded = context.makeImage() else { return image }
        return UIImage(cgImage: shaded, scale: image.scale, orientation: .up)
    }

    private func ridge(_ phase: Double) -> Double {
        let wave = cos(2 * .pi * phase)
        if wave >= 0 { return wave * wave * wave }
        let seam = wave * wave
        return -0.42 * seam * seam
    }

    private func channelValue(_ channel: UInt8, _ tint: Double, _ alpha: Double) -> UInt8 {
        UInt8(min(alpha, max(0, Double(channel) + tint)))
    }
}
