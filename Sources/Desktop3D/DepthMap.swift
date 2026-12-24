import Foundation

/// How near each part of a photo is. Each pixel has 4 numbers:
/// 1. how near it is (0 = furthest, 1 = nearest)
/// 2. how near the thing behind it is
/// 3 and 4. where to find that thing in the photo (left/right, up/down)
struct DepthMap {
    let width: Int
    let height: Int
    let pixels: [Float16]

    /// `raw` comes from the AI. Higher means nearer.
    init(raw: [Float], width: Int, height: Int) {
        self.width = width
        self.height = height

        // Make the numbers go from 0 to 1. Skip the few most extreme ones.
        let sorted = raw.sorted()
        let low = sorted[sorted.count / 100]
        let high = sorted[sorted.count * 199 / 200]
        let span = max(high - low, 0.000001)
        // An almost flat picture should stay almost flat.
        let strength = min(1, span / (0.25 * max(high, 0.000001)))
        var near = raw.map { min(max(($0 - low) / span, 0), 1) * strength }

        // The AI makes soft edges. Make each edge pixel either near or far.
        let smallest = DepthMap.spread(near, width, height) { min($0, $1) }
        let biggest = DepthMap.spread(near, width, height) { max($0, $1) }
        for i in near.indices {
            let jump = biggest[i] - smallest[i]
            if jump > 0.12 {
                near[i] = near[i] - smallest[i] > jump * 0.35 ? biggest[i] : smallest[i]
            }
        }
        // Make near things 2 pixels bigger, so that no thin outline stays behind.
        near = DepthMap.spread(near, width, height) { max($0, $1) }

        // Walk from far things in behind near things, 44 pixels deep. `source`
        // remembers which far pixel each near pixel should show.
        var source = Array(near.indices)
        for _ in 0..<44 {
            var next = source
            for y in 0..<height {
                for x in 0..<width {
                    let i = y * width + x
                    var best = near[source[i]]
                    if x > 0 { DepthMap.take(source[i - 1], near, &best, &next[i]) }
                    if x < width - 1 { DepthMap.take(source[i + 1], near, &best, &next[i]) }
                    if y > 0 { DepthMap.take(source[i - width], near, &best, &next[i]) }
                    if y < height - 1 { DepthMap.take(source[i + width], near, &best, &next[i]) }
                }
            }
            source = next
        }

        var pixels = [Float16](repeating: 0, count: width * height * 4)
        for i in near.indices {
            let x = Float(source[i] % width - i % width)
            let y = Float(source[i] / width - i / width)
            let distance = (x * x + y * y).squareRoot()
            // Go 2 pixels further, to stay away from the edge.
            let more = distance > 0 ? (distance + 2) / distance : 0
            pixels[i * 4] = Float16(near[i])
            pixels[i * 4 + 1] = Float16(near[source[i]])
            pixels[i * 4 + 2] = Float16(x * more / Float(width))
            pixels[i * 4 + 3] = Float16(y * more / Float(height))
        }
        self.pixels = pixels
    }

    private static func take(_ other: Int, _ near: [Float], _ best: inout Float, _ result: inout Int) {
        if near[other] < best - 0.06 {
            best = near[other]
            result = other
        }
    }

    /// The smallest or biggest value within 2 pixels.
    private static func spread(_ values: [Float], _ width: Int, _ height: Int, pick: (Float, Float) -> Float) -> [Float] {
        var rows = values
        for y in 0..<height {
            for x in 0..<width {
                var best = values[y * width + x]
                for i in max(0, x - 2)...min(width - 1, x + 2) { best = pick(best, values[y * width + i]) }
                rows[y * width + x] = best
            }
        }
        var result = rows
        for y in 0..<height {
            for x in 0..<width {
                var best = rows[y * width + x]
                for i in max(0, y - 2)...min(height - 1, y + 2) { best = pick(best, rows[i * width + x]) }
                result[y * width + x] = best
            }
        }
        return result
    }
}
