import CoreVideo
import Foundation
import Metal
import QuartzCore

/// The same numbers in the same order as in the shader.
struct SceneNumbers {
    var eye: SIMD4<Float>
    var size: SIMD4<Float>
    var count: SIMD4<UInt32>
}

struct WindowNumbers {
    var place = SIMD4<Float>()
    var turn = SIMD4<Float>()
    var look = SIMD4<Float>()
    var shadow = SIMD4<Float>()
    var box = SIMD4<Float>()
}

/// Draws the whole scene in one go on the graphics chip. There is one for the whole app.
final class Renderer: @unchecked Sendable {
    static let mostWindows = 12
    static let mostLayers = 10
    static let shared: Renderer = {
        do {
            return try Renderer()
        } catch {
            print("The graphics chip can't draw this: \(error)")
            exit(1)
        }
    }()

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let blank: MTLTexture
    private var cache: CVMetalTextureCache?
    /// Never let more than 2 pictures wait for the chip. More would only make everything late.
    private let free = DispatchSemaphore(value: 2)

    /// A picture of a window. The chip reads it straight from the memory of macOS, without a copy.
    struct Picture {
        let buffer: CVPixelBuffer
        let link: CVMetalTexture
        let texture: MTLTexture
    }

    /// A wallpaper, and which part of its pictures is where on the screen.
    struct Hanging {
        let wall: Wall
        let map: [SIMD4<Float>]
    }

    enum Problem: Error { case noChip }

    private init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw Problem.noChip }
        self.device = device
        self.queue = queue

        let library = try device.makeLibrary(source: sceneShader, options: nil)
        let recipe = MTLRenderPipelineDescriptor()
        recipe.vertexFunction = library.makeFunction(name: "sceneVertex")
        recipe.fragmentFunction = library.makeFunction(name: "sceneFragment")
        recipe.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: recipe)

        let dot = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
        guard let blank = device.makeTexture(descriptor: dot) else { throw Problem.noChip }
        let nothing: [UInt8] = [0, 0, 0, 0]
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: nothing, bytesPerRow: 4)
        self.blank = blank
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
    }

    func picture(of buffer: CVPixelBuffer) -> Picture? {
        guard let cache else { return nil }
        var link: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, buffer, nil, .bgra8Unorm,
            CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &link
        )
        guard let link, let texture = CVMetalTextureGetTexture(link) else { return nil }
        return Picture(buffer: buffer, link: link, texture: texture)
    }

    /// `windows` go from near to far. `walls` is the wallpaper, and the old one while it fades. Returns false when the chip is still busy with the
    /// last pictures. Then try again at the next screen refresh, and never wait.
    func draw(
        on layer: CAMetalLayer, scene: SceneNumbers, windows: [WindowNumbers], pictures: [Picture?],
        walls: [Hanging], done: @escaping @Sendable (Double) -> Void
    ) -> Bool {
        guard free.wait(timeout: .now()) == .success else { return false }
        guard let drawable = layer.nextDrawable(), let commands = queue.makeCommandBuffer() else {
            free.signal()
            return false
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare // every pixel gets a new color anyway
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            free.signal()
            return false
        }

        var textures = [MTLTexture?](repeating: blank, count: Renderer.mostWindows + Renderer.mostLayers * 2)
        for (index, picture) in pictures.enumerated() {
            if let picture { textures[index] = picture.texture }
        }
        // The old wallpaper has its own places, after those of the new one.
        var mapList = [SIMD4<Float>](repeating: SIMD4<Float>(), count: Renderer.mostLayers * 2)
        for (which, hanging) in walls.enumerated() {
            let first = which * Renderer.mostLayers
            for (index, part) in hanging.wall.layers.enumerated() { textures[Renderer.mostWindows + first + index] = part.texture }
            for (index, numbers) in hanging.map.enumerated() { mapList[first + index] = numbers }
        }
        // The list must not be empty.
        let windowList = windows.isEmpty ? [WindowNumbers()] : windows
        var sceneCopy = scene
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&sceneCopy, length: MemoryLayout<SceneNumbers>.stride, index: 0)
        encoder.setFragmentBytes(windowList, length: MemoryLayout<WindowNumbers>.stride * windowList.count, index: 1)
        encoder.setFragmentBytes(mapList, length: MemoryLayout<SIMD4<Float>>.stride * mapList.count, index: 2)
        encoder.setFragmentTextures(textures, range: 0..<textures.count)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        commands.addCompletedHandler { [free] finished in
            // Keep the pictures until here, or macOS could draw in them too early.
            withExtendedLifetime(pictures) {}
            free.signal()
            done(finished.gpuEndTime - finished.gpuStartTime)
        }
        commands.present(drawable)
        commands.commit()
        return true
    }
}
