import CoreGraphics
import Foundation
import ImageIO
import Metal

/// A 3D wallpaper in the memory of the graphics chip. All desktops share the same one.
/// Far pictures slide more than near ones, so you can look behind the near ones.
final class Wall: @unchecked Sendable {
    struct Layer {
        let texture: MTLTexture
        let width: Double // of the whole picture, in pixels
        let height: Double
        let top: Double // the rows that we kept
        let bottom: Double
        /// How much it moves with your head: 0 is like the glass, 1 is endlessly far away.
        let slide: Double
    }

    /// Pictures are bigger than the screen, so there is more to see when you lean.
    static let extra = 1.5

    /// From near to far.
    let layers: [Layer]

    private init(layers: [Layer]) {
        self.layers = layers
    }

    /// This takes a moment, so don't do it on the main thread. `files` go from far to near.
    static func load(_ files: [URL], widest: Int) -> Wall? {
        let files = Array(files.prefix(Renderer.mostLayers))
        var layers: [Layer] = []
        // From this row down, nearer pictures hide everything. 1 is the bottom.
        var hiddenFrom = 1.0
        for (index, file) in files.enumerated().reversed() {
            autoreleasepool {
                guard let canvas = draw(file, widest: widest) else { return }
                let rows = usefulRows(of: canvas)
                let height = Double(canvas.height)
                // Leave out the empty top, and the bottom that you can never see.
                // Keep a bit extra, because the pictures also move up and down.
                let top = Int(max(0, rows.first - 0.015) * height)
                let bottom = min(canvas.height, Int((hiddenFrom + 0.135) * height))
                hiddenFrom = min(hiddenFrom, rows.solid)
                guard bottom > top, let texture = upload(canvas, top: top, bottom: bottom) else { return }

                let near = files.count > 1 ? Double(index) / Double(files.count - 1) : 0
                layers.append(Layer(
                    texture: texture, width: Double(canvas.width), height: height,
                    top: Double(top), bottom: Double(bottom), slide: 0.93 - near * 0.31
                ))
            }
        }
        return layers.isEmpty ? nil : Wall(layers: layers)
    }

    /// For every picture: which part of it is at which point of the screen.
    /// part = point (in cm) * the first 2 numbers + the last 2 numbers
    /// `closer` is how much closer the whole wallpaper is than normal, in cm.
    func map(head: Head, screen: ScreenSize, closer: Double) -> [SIMD4<Float>] {
        let wide = screen.halfWidth * 2, high = screen.halfHeight * 2
        return layers.map { layer -> SIMD4<Float> in
            let depth = Head.normalDistance * layer.slide / (1 - layer.slide)
            // Closer to the screen, you see more of the scene, so it gets smaller.
            let zoom = min(max(Projection.scale(depth: depth, head: head) / (1 - layer.slide), 0.85), 1.15)
            // When you come closer, near things grow faster than far things.
            let far = Head.normalDistance + depth
            let grow = far / (far - closer)
            let cm = max(wide / layer.width, high / layer.height) * Wall.extra * zoom * grow // of one pixel

            // Slow down near the edge of the picture, so you never see past it.
            let x = soft(head.x * layer.slide, limit: (layer.width * cm - wide) / 2)
            let y = soft(head.y * layer.slide, limit: (layer.height * cm - high) / 2)
            let acrossX = 1 / (layer.width * cm)
            let acrossY = 1 / ((layer.bottom - layer.top) * cm)
            let middle = (layer.height / 2 - layer.top) / (layer.bottom - layer.top)
            let startX = 0.5 - x * acrossX
            let startY = middle - y * acrossY
            return SIMD4<Float>(Float(acrossX), Float(acrossY), Float(startX), Float(startY))
        }
    }

    /// Almost the same number when it is small, but never more than the limit.
    private func soft(_ value: Double, limit: Double) -> Double {
        limit > 0 ? limit * tanh(value / limit) : 0
    }

    // MARK: - Loading

    private static func draw(_ file: URL, widest: Int) -> CGContext? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        // More pixels than the screen can show would only cost time.
        let shrink = min(1, Double(widest) / Double(image.width))
        let width = Int(Double(image.width) * shrink), height = Int(Double(image.height) * shrink)
        guard let canvas = makeCanvas(width, height) else { return nil }
        canvas.interpolationQuality = .high
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return canvas
    }

    private static func makeCanvas(_ width: Int, _ height: Int) -> CGContext? {
        guard width > 0, height > 0, let colors = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: colors,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
    }

    /// `first` is the first row with something in it. From `solid` down, nothing is see-through.
    /// 0 is the top and 1 is the bottom.
    private static func usefulRows(of canvas: CGContext) -> (first: Double, solid: Double) {
        // A small copy is enough to find out.
        let width = 64, height = 400
        guard let image = canvas.makeImage(), let small = makeCanvas(width, height) else { return (0, 1) }
        small.interpolationQuality = .high
        small.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = small.data?.assumingMemoryBound(to: UInt8.self) else { return (0, 1) }

        var first = 0
        while first < height && !hasSomething(data, row: first, width: width) { first += 1 }
        // The outer pixels of a small copy can be a bit see-through, so don't look at them.
        var solid = height - 3
        while solid > 0 && isSolid(data, row: solid - 1, width: width) { solid -= 1 }
        return (Double(first) / Double(height), Double(solid) / Double(height))
    }

    private static func hasSomething(_ data: UnsafeMutablePointer<UInt8>, row: Int, width: Int) -> Bool {
        for column in 0..<width where data[(row * width + column) * 4 + 3] > 0 { return true }
        return false
    }

    private static func isSolid(_ data: UnsafeMutablePointer<UInt8>, row: Int, width: Int) -> Bool {
        for column in 1..<(width - 1) where data[(row * width + column) * 4 + 3] < 254 { return false }
        return true
    }

    private static func upload(_ canvas: CGContext, top: Int, bottom: Int) -> MTLTexture? {
        let device = Renderer.shared.device
        let recipe = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: canvas.width, height: bottom - top, mipmapped: false
        )
        recipe.usage = .shaderRead
        recipe.storageMode = .shared
        guard let bytes = canvas.data, let open = device.makeTexture(descriptor: recipe) else { return nil }
        open.replace(
            region: MTLRegionMake2D(0, 0, canvas.width, bottom - top), mipmapLevel: 0,
            withBytes: bytes.advanced(by: top * canvas.bytesPerRow), bytesPerRow: canvas.bytesPerRow
        )
        // In its own memory, the chip can pack the picture, and then it reads it faster.
        recipe.storageMode = .private
        guard let packed = device.makeTexture(descriptor: recipe),
              let commands = Renderer.shared.queue.makeCommandBuffer(),
              let copier = commands.makeBlitCommandEncoder() else { return open }
        copier.copy(from: open, to: packed)
        copier.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return packed
    }
}
