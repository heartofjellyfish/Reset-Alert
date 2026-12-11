import UIKit

/// Uses the shape of the typeset glyphs as a pattern for laying satin stitches.
enum SatinEmbroidery {
    static func render(over glyphs: UIImage, pointSize: CGFloat) -> UIImage {
        guard let mask = GlyphMask(glyphs) else { return glyphs }
        let spacing = min(2.6, max(1.7, pointSize * 0.052))
        let fibers = mask.stitches(spacing: spacing)
        guard !fibers.isEmpty else { return glyphs }

        let bounds = CGRect(origin: .zero, size: glyphs.size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = glyphs.scale
        let surface = UIGraphicsImageRenderer(bounds: bounds, format: format)

        let threads = surface.image { renderer in
            let context = renderer.cgContext
            context.setLineCap(.round)
            for (index, stitch) in fibers.enumerated() {
                let variation = CGFloat((index * 17) % 13) / 13
                let body = spacing * 0.84
                context.setStrokeColor(UIColor(red: 0.10, green: 0.046, blue: 0.020, alpha: 0.92).cgColor)
                context.setLineWidth(body + 0.57)
                context.addPath(stitch.path(offset: 0.37))
                context.strokePath()

                context.setStrokeColor(UIColor(red: 0.31 + variation * 0.10,
                                               green: 0.143 + variation * 0.06,
                                               blue: 0.058 + variation * 0.03, alpha: 0.97).cgColor)
                context.setLineWidth(body)
                context.addPath(stitch.path(offset: 0))
                context.strokePath()

                context.setStrokeColor(UIColor(red: 0.66 + variation * 0.11, green: 0.39 + variation * 0.07,
                                               blue: 0.185 + variation * 0.05, alpha: 0.89).cgColor)
                context.setLineWidth(body * 0.24)
                context.addPath(stitch.path(offset: -body * 0.25, inset: 0.08))
                context.strokePath()

                context.setStrokeColor(UIColor(red: 0.79, green: 0.49, blue: 0.26, alpha: 0.30).cgColor)
                context.setLineWidth(body * 0.15)
                context.addPath(stitch.path(offset: body * 0.08, inset: 0.18))
                context.strokePath()
            }
            // The same native glyph image acts as the alpha mask, keeping counters
            // and outer edges sharp even where threads overlap at a junction.
            glyphs.draw(in: bounds, blendMode: .destinationIn, alpha: 1)
        }

        return surface.image { _ in
            glyphs.draw(in: bounds)
            threads.draw(in: bounds)
        }
    }

    private struct Stitch {
        let from: CGPoint
        let to: CGPoint
        let tangent: CGVector

        func path(offset: CGFloat, inset: CGFloat = 0) -> CGPath {
            let dx = to.x - from.x, dy = to.y - from.y
            let length = hypot(dx, dy)
            let bend = min(1.5, length * 0.19)
            let start = CGPoint(x: from.x + dx * inset + tangent.dx * offset,
                                y: from.y + dy * inset + tangent.dy * offset)
            let end = CGPoint(x: to.x - dx * inset + tangent.dx * offset,
                              y: to.y - dy * inset + tangent.dy * offset)
            let middle = CGPoint(x: (start.x + end.x) / 2 + bend * tangent.dx,
                                 y: (start.y + end.y) / 2 + bend * tangent.dy)
            let path = CGMutablePath()
            path.move(to: start)
            path.addQuadCurve(to: end, control: middle)
            return path
        }
    }

    private struct GlyphMask {
        let width: Int
        let height: Int
        let scale: CGFloat = 1.55
        let ink: [UInt8]
        let filled: [Int]

        init?(_ image: UIImage) {
            guard let source = image.cgImage else { return nil }
            let width = Int(ceil(image.size.width * scale)) + 2
            let height = Int(ceil(image.size.height * scale)) + 2
            guard width > 2, height > 2, let context = CGContext(data: nil, width: width, height: height,
                 bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                 let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            self.width = width
            self.height = height
            context.draw(source, in: CGRect(x: 1, y: 1, width: width - 2, height: height - 2))
            var ink = [UInt8](repeating: 0, count: width * height)
            var filled: [Int] = []
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let index = y * width + x
                    if bytes[index * 4 + 3] >= 122 {
                        ink[index] = 1
                        filled.append(index)
                    }
                }
            }
            self.ink = ink
            self.filled = filled
        }

        func stitches(spacing: CGFloat) -> [Stitch] {
            let skeleton = centerlines()
            let nodes = filled.filter { skeleton[$0] != 0 }
            let graph = Dictionary(uniqueKeysWithValues: nodes.map { ($0, adjacent($0, in: skeleton)) })
            var used = Set<Edge>()
            var paths: [[CGPoint]] = []

            func follow(_ start: Int, _ neighbor: Int) {
                if used.contains(Edge(start, neighbor)) { return }
                var path = [point(start)]
                var previous = start
                var current = neighbor
                while used.insert(Edge(previous, current)).inserted {
                    path.append(point(current))
                    guard let steps = graph[current], steps.count == 2 else { break }
                    let next = steps[0] == previous ? steps[1] : steps[0]
                    previous = current
                    current = next
                }
                paths.append(path)
            }

            // Start at junctions and tips, then walk any closed loops (for example, a zero).
            for node in nodes where graph[node]?.count != 2 {
                for neighbor in graph[node] ?? [] { follow(node, neighbor) }
            }
            for node in nodes {
                for neighbor in graph[node] ?? [] { follow(node, neighbor) }
            }
            let lineStitches = paths.flatMap { stitches(on: $0, spacing: spacing * scale) }
            // Dots can shrink to a single skeleton pixel. Give that small shape
            // a short bundle of stitches instead of leaving it flat.
            let dotStitches = nodes.filter { graph[$0]?.isEmpty == true }.flatMap { node in
                let center = point(node)
                return [-0.55, 0, 0.55].compactMap { offset -> Stitch? in
                    let seed = CGPoint(x: center.x, y: center.y + offset * spacing * scale)
                    let y = Int(seed.y.rounded())
                    guard y > 0, y < height - 1, ink[y * width + Int(seed.x)] != 0 else { return nil }
                    return crossStitch(at: seed, tangent: CGVector(dx: 0, dy: 1))
                }
            }
            return lineStitches + dotStitches
        }

        private func point(_ index: Int) -> CGPoint {
            CGPoint(x: index % width, y: index / width)
        }

        private func adjacent(_ index: Int, in pixels: [UInt8]) -> [Int] {
            let top = index - width, bottom = index + width
            var neighbors = [top, index - 1, index + 1, bottom].filter { pixels[$0] != 0 }
            if pixels[top] == 0, pixels[index - 1] == 0, pixels[top - 1] != 0 { neighbors.append(top - 1) }
            if pixels[top] == 0, pixels[index + 1] == 0, pixels[top + 1] != 0 { neighbors.append(top + 1) }
            if pixels[bottom] == 0, pixels[index - 1] == 0, pixels[bottom - 1] != 0 { neighbors.append(bottom - 1) }
            if pixels[bottom] == 0, pixels[index + 1] == 0, pixels[bottom + 1] != 0 { neighbors.append(bottom + 1) }
            return neighbors
        }

        // Zhang–Suen thinning removes the glyph edges while keeping stroke connections.
        private func centerlines() -> [UInt8] {
            var pixels = ink
            var remove: [Int] = []
            var changed = true
            while changed {
                changed = false
                for firstPass in [true, false] {
                    remove.removeAll(keepingCapacity: true)
                    for index in filled where pixels[index] != 0 {
                        let n = pixels[index - width], ne = pixels[index - width + 1]
                        let e = pixels[index + 1], se = pixels[index + width + 1]
                        let s = pixels[index + width], sw = pixels[index + width - 1]
                        let w = pixels[index - 1], nw = pixels[index - width - 1]
                        let count = n + ne + e + se + s + sw + w + nw
                        guard count >= 2 && count <= 6 else { continue }
                        let entries = (1-n)*ne + (1-ne)*e + (1-e)*se + (1-se)*s
                            + (1-s)*sw + (1-sw)*w + (1-w)*nw + (1-nw)*n
                        guard entries == 1 else { continue }
                        if firstPass {
                            guard n*e*s == 0 && e*s*w == 0 else { continue }
                        } else {
                            guard n*e*w == 0 && n*s*w == 0 else { continue }
                        }
                        remove.append(index)
                    }
                    if !remove.isEmpty { changed = true }
                    for index in remove { pixels[index] = 0 }
                }
            }
            return pixels
        }

        private func stitches(on path: [CGPoint], spacing: CGFloat) -> [Stitch] {
            guard path.count >= 2 else { return [] }
            var lengths: [CGFloat] = [0]
            for index in 1..<path.count {
                lengths.append(lengths[index-1] + hypot(path[index].x - path[index-1].x,
                                                        path[index].y - path[index-1].y))
            }
            guard let length = lengths.last, length >= spacing * 0.60 else { return [] }

            func sample(_ distance: CGFloat) -> CGPoint {
                let d = min(max(0, distance), length)
                let index = lengths.firstIndex { $0 >= d } ?? (lengths.count - 1)
                if index == 0 { return path[0] }
                let part = (d - lengths[index-1]) / (lengths[index] - lengths[index-1])
                return CGPoint(x: path[index-1].x + (path[index].x - path[index-1].x) * part,
                               y: path[index-1].y + (path[index].y - path[index-1].y) * part)
            }

            var result: [Stitch] = []
            for d in stride(from: min(length / 2, spacing / 2), through: length, by: spacing) {
                let center = sample(d)
                let before = sample(d - 1.55 * scale), after = sample(d + 1.55 * scale)
                let dx = after.x - before.x, dy = after.y - before.y
                let magnitude = hypot(dx, dy)
                guard magnitude > 0 else { continue }
                var tangent = CGVector(dx: dx / magnitude, dy: dy / magnitude)
                // Orient the highlight toward a light above the screen, even on
                // paths traced in opposite directions.
                if tangent.dy < 0 || (tangent.dy == 0 && tangent.dx < 0) {
                    tangent = CGVector(dx: -tangent.dx, dy: -tangent.dy)
                }
                if let stitch = crossStitch(at: center, tangent: tangent) {
                    result.append(stitch)
                }
            }
            return result
        }

        private func crossStitch(at center: CGPoint, tangent: CGVector) -> Stitch? {
            let normal = CGVector(dx: -tangent.dy, dy: tangent.dx)
            let a = edge(from: center, along: normal)
            let b = edge(from: center, along: CGVector(dx: -normal.dx, dy: -normal.dy))
            guard hypot(a.x - b.x, a.y - b.y) > scale * 0.60 else { return nil }
            return Stitch(from: screenPoint(a), to: screenPoint(b), tangent: tangent)
        }

        private func screenPoint(_ point: CGPoint) -> CGPoint {
            CGPoint(x: (point.x - 0.5) / scale, y: (point.y - 0.5) / scale)
        }

        private func edge(from origin: CGPoint, along vector: CGVector) -> CGPoint {
            var last = origin
            for distance in stride(from: 0.45, through: 30.0, by: 0.45) {
                let candidate = CGPoint(x: origin.x + vector.dx * distance, y: origin.y + vector.dy * distance)
                let x = Int(candidate.x.rounded()), y = Int(candidate.y.rounded())
                if x <= 0 || x >= width - 1 || y <= 0 || y >= height - 1 || ink[y * width + x] == 0 {
                    return last
                }
                last = candidate
            }
            return last
        }
    }

    private struct Edge: Hashable {
        let low: Int
        let high: Int

        init(_ first: Int, _ second: Int) {
            low = min(first, second)
            high = max(first, second)
        }
    }
}
