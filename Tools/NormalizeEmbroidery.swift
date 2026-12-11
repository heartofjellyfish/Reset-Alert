import AppKit
import ImageIO
import UniformTypeIdentifiers

// Usage: swift Tools/NormalizeEmbroidery.swift capitals.png lowercase.png figures.png ResetAlerts
// These crop boundaries are specific to the three generated source sheets.
let uppercase = Sheet(rows: [
    Row("ABCDEFG", 0, 266, [0, 280, 502, 718, 951, 1172, 1387, 1659]),
    Row("HIJKLMN", 266, 488, [0, 277, 479, 703, 947, 1150, 1405, 1659]),
    Row("OPQRSTU", 488, 732, [0, 267, 480, 713, 952, 1157, 1391, 1659]),
    Row("VWXYZ", 732, 948, [0, 254, 499, 715, 948, 1170]),
])
let lowercase = Sheet(rows: [
    Row("abcdefg", 0, 243, [0, 253, 486, 709, 954, 1171, 1409, 1659]),
    Row("hijklmn", 243, 485, [0, 269, 471, 687, 962, 1137, 1425, 1659]),
    Row("opqrstu", 485, 719, [0, 242, 479, 724, 940, 1168, 1398, 1659]),
    Row("vwxyz", 719, 948, [0, 229, 490, 711, 948, 1170]),
])
let numerals = Sheet(rows: [
    Row("012345", 0, 303, [0, 318, 579, 887, 1175, 1480, 1774]),
    Row("6789:–", 303, 594, [0, 296, 590, 888, 1206, 1447, 1774]),
    Row(".,/+()", 594, 887, [0, 300, 580, 878, 1191, 1477, 1774]),
])

struct Sheet { let rows: [Row] }
struct Row {
    let characters: String
    let top: Int
    let bottom: Int
    let boundaries: [Int]

    init(_ characters: String, _ top: Int, _ bottom: Int, _ boundaries: [Int]) {
        precondition(boundaries.count == characters.count + 1)
        self.characters = characters
        self.top = top
        self.bottom = bottom
        self.boundaries = boundaries
    }
}

struct Metric: Encodable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int
    let capWidth: Double
    let capHeight: Double
    let descent: Double
}

private struct Pixels {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(_ image: CGImage) {
        width = image.width
        height = image.height
        let context = bitmap(width: width, height: height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        bytes = Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                                          count: width * height * 4))
    }

    func atlasCrop(in cell: CGRect) -> (image: CGImage, aspect: Double) {
        var minX = Int(cell.maxX), minY = Int(cell.maxY)
        var maxX = Int(cell.minX), maxY = Int(cell.minY)
        for y in Int(cell.minY)..<Int(cell.maxY) {
            for x in Int(cell.minX)..<Int(cell.maxX) where bytes[(y * width + x) * 4 + 3] > 135 {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
        precondition(maxX > minX && maxY > minY, "No glyph in \(cell)")
        let left = max(Int(cell.minX), minX - 2), right = min(Int(cell.maxX), maxX + 3)
        let top = max(Int(cell.minY), minY - 2), bottom = min(Int(cell.maxY), maxY + 3)
        let w = right - left, h = bottom - top
        let context = bitmap(width: w, height: h)
        let result = context.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<h {
            for x in 0..<w {
                let input = ((top + y) * width + left + x) * 4
                let output = (y * w + x) * 4
                let sourceAlpha = Double(bytes[input + 3])
                guard sourceAlpha > 36 else { continue }
                let coverage = min(1, (sourceAlpha - 36) / 208)
                // Store only thread density, separate from its stock chestnut pigment.
                let brightness = (0.61 * Double(bytes[input]) + 0.30 * Double(bytes[input + 1])
                                + 0.09 * Double(bytes[input + 2])) / sourceAlpha
                let density = min(1, max(0, (brightness - 0.039) * 1.84))
                let value = UInt8(255 * density * coverage)
                result[output] = value
                result[output + 1] = value
                result[output + 2] = value
                result[output + 3] = UInt8(255 * coverage)
            }
        }
        return (context.makeImage()!, Double(w) / Double(h))
    }
}

private func bitmap(width: Int, height: Int) -> CGContext {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
              space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
}

private func typography(_ c: Character) -> (height: Double, descent: Double) {
    if c.isUppercase || c.isNumber { return (1, c == "Q" ? 0.08 : 0) }
    if "gpqy".contains(c) { return (0.97, 0.24) }
    if c == "j" { return (1.18, 0.24) }
    if "bdfhkltij".contains(c) { return (0.97, 0) }
    switch c {
    case ":": return (0.61, -0.15)
    case "–": return (0.17, -0.38)
    case ".": return (0.21, 0)
    case ",": return (0.33, 0.13)
    case "+": return (0.66, -0.14)
    case "/", "(", ")": return (1.03, 0.04)
    default: return (0.73, 0)
    }
}

precondition(CommandLine.arguments.count == 5)
let locations = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
let destination = locations[3]
let pitch = 184, columns = 9, rowCount = 8
let atlas = bitmap(width: columns * pitch, height: rowCount * pitch)
atlas.interpolationQuality = .high
var metrics: [String: Metric] = [:]
for (sheet, url) in zip([uppercase, lowercase, numerals], locations) {
    let input = CGImageSourceCreateWithURL(url as CFURL, nil)!
    let pixels = Pixels(CGImageSourceCreateImageAtIndex(input, 0, nil)!)
    for row in sheet.rows {
        for (column, glyph) in row.characters.enumerated() {
            let left = row.boundaries[column], right = row.boundaries[column + 1]
            let region = CGRect(x: left, y: row.top, width: right - left, height: row.bottom - row.top)
            let (crop, aspect) = pixels.atlasCrop(in: region)
            let index = metrics.count
            let sampling = min(Double(pitch - 4) / Double(crop.width), Double(pitch - 4) / Double(crop.height))
            let w = Int((Double(crop.width) * sampling).rounded())
            let h = Int((Double(crop.height) * sampling).rounded())
            let x = (index % columns) * pitch + 2
            let y = (index / columns) * pitch + 2
            atlas.draw(crop, in: CGRect(x: x, y: rowCount * pitch - y - h, width: w, height: h))
            let shape = typography(glyph)
            metrics[String(glyph)] = Metric(x: x, y: y, width: w, height: h,
                                             capWidth: aspect * shape.height,
                                             capHeight: shape.height, descent: shape.descent)
        }
    }
}
precondition(metrics.count == 70, "Expected A–Z, a–z, 0–9 and eight punctuation glyphs")
let atlasFile = destination.appendingPathComponent("Assets.xcassets/EmbroideryAtlas.imageset/Atlas.png")
let writer = CGImageDestinationCreateWithURL(atlasFile as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(writer, atlas.makeImage()!, nil)
precondition(CGImageDestinationFinalize(writer))
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
try encoder.encode(metrics).write(to: destination.appendingPathComponent("EmbroideryMetrics.json"))
print("Packed \(metrics.count) glyphs")
