import AppKit
import ImageIO
import Metal
import QuartzCore

/// Anything that can be behind the windows.
@MainActor
protocol Backdrop: AnyObject {
    var backdropLayer: CALayer { get }
    func draw(head: Head)
}

extension Room: Backdrop {
    var backdropLayer: CALayer { layer }
}

/// Your wallpaper in 3D. Near things slide less than far things.
@MainActor
final class Wallpaper: Backdrop {
    /// The same numbers in the same order as in the shader.
    private struct Uniforms {
        var head: SIMD4<Float>
        var screenCm: SIMD2<Float>
        var photoCm: SIMD2<Float>
        var range: SIMD2<Float>
        var texel: SIMD2<Float>
        var pixels: SIMD2<Float>
    }

    var backdropLayer: CALayer { metal }
    /// Called when the depth is ready and the wallpaper must be drawn again.
    var onReady: (() -> Void)?

    private let metal = CAMetalLayer()
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let photo: MTLTexture
    private var depth: MTLTexture
    private let screen: ScreenSize
    private let photoCm: SIMD2<Float>
    private static let colors = CGColorSpace(name: CGColorSpace.displayP3)!

    /// nil when the graphics chip can't do it.
    init?(photo picture: CGImage, screen: ScreenSize, pixelsPerPoint: CGFloat) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let pipeline = Wallpaper.makePipeline(device),
              let photo = Wallpaper.makePhoto(picture, device, queue),
              let flat = Wallpaper.makeDepth([0, 0, 0, 0], width: 1, height: 1, device) else { return nil }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
        self.photo = photo
        self.screen = screen
        depth = flat

        // Fill the screen, and make it 30% bigger, so there is more to see when you lean.
        let width = Double(picture.width), height = Double(picture.height)
        let cmPerPixel = max(screen.halfWidth * 2 / width, screen.halfHeight * 2 / height) * 1.3
        photoCm = SIMD2(Float(width * cmPerPixel), Float(height * cmPerPixel))

        let scale = min(pixelsPerPoint, 1.5) // sharp enough, and keeps your Mac cooler
        metal.device = device
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = Wallpaper.colors
        metal.frame = CGRect(origin: .zero, size: screen.points)
        metal.contentsScale = scale
        metal.drawableSize = CGSize(width: screen.points.width * scale, height: screen.points.height * scale)
        metal.isOpaque = true
        metal.presentsWithTransaction = true // move together with the windows

        Task { [weak self] in
            guard let map = await DepthFinder.map(of: picture) else { return }
            self?.use(map)
        }
    }

    private func use(_ map: DepthMap) {
        guard let new = Wallpaper.makeDepth(map.pixels, width: map.width, height: map.height, device) else { return }
        depth = new
        onReady?()
    }

    func draw(head: Head) {
        guard let drawable = metal.nextDrawable(), let commands = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }

        var uniforms = Uniforms(
            head: SIMD4(Float(head.x), Float(head.y), Float(head.z), Float(Head.normalDistance)),
            screenCm: SIMD2(Float(screen.halfWidth * 2), Float(screen.halfHeight * 2)),
            photoCm: photoCm,
            range: SIMD2(0.6, 0.9),
            texel: SIMD2(1 / Float(depth.width), 1 / Float(depth.height)),
            pixels: SIMD2(Float(drawable.texture.width), Float(drawable.texture.height))
        )
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(photo, index: 0)
        encoder.setFragmentTexture(depth, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilScheduled()
        drawable.present()
    }

    /// Read a wallpaper file. nil when it isn't a picture, for example a video wallpaper.
    static func load(_ file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func makePipeline(_ device: MTLDevice) -> MTLRenderPipelineState? {
        do {
            let library = try device.makeLibrary(source: wallpaperShader, options: nil)
            let recipe = MTLRenderPipelineDescriptor()
            recipe.vertexFunction = library.makeFunction(name: "wallpaperVertex")
            recipe.fragmentFunction = library.makeFunction(name: "wallpaperFragment")
            recipe.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try device.makeRenderPipelineState(descriptor: recipe)
        } catch {
            print("The 3D wallpaper does not work: \(error)")
            return nil
        }
    }

    private static func makePhoto(_ picture: CGImage, _ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
        let shrink = min(1, 6144 / Double(max(picture.width, picture.height)))
        let width = Int(Double(picture.width) * shrink), height = Int(Double(picture.height) * shrink)
        guard width > 0, height > 0, let canvas = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colors,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        canvas.interpolationQuality = .high
        canvas.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))

        let recipe = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: true)
        guard let bytes = canvas.data,
              let texture = device.makeTexture(descriptor: recipe),
              let commands = queue.makeCommandBuffer(),
              let copier = commands.makeBlitCommandEncoder() else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: canvas.bytesPerRow)
        copier.generateMipmaps(for: texture) // smaller copies, for a clean picture
        copier.endEncoding()
        commands.commit()
        return texture
    }

    private static func makeDepth(_ pixels: [Float16], width: Int, height: Int, _ device: MTLDevice) -> MTLTexture? {
        let recipe = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        guard let texture = device.makeTexture(descriptor: recipe) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: width * 8)
        return texture
    }
}
