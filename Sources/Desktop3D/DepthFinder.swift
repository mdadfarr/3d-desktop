import CoreGraphics
import CoreML
import CoreVideo
import CryptoKit
import Foundation

/// Finds what is near and what is far in a photo, with an AI model that runs on
/// your Mac: Depth Anything V2 Small, in the version that Apple publishes.
enum DepthFinder {
    private static let width = 518 // the size that the model needs
    private static let height = 392

    private static let source = "https://huggingface.co/apple/coreml-depth-anything-v2-small/resolve/cfef6f6f2a70783dedc0bfae40cecbc2052285d3/DepthAnythingV2SmallF16.mlpackage/"
    /// Each file, and the fingerprint that it must have.
    private static let files: [(path: String, sha256: String?)] = [
        ("Manifest.json", nil),
        ("Data/com.apple.CoreML/model.mlmodel", "44ac97a3efcfd52113183fb2862ff59cd0368e9ec2e30a90a54980dd11407042"),
        ("Data/com.apple.CoreML/weights/weight.bin", "fa60d9b6a155734f59029ebb882fd54e549bfaee3539c1a9cbd2cbbab64a0fed"),
    ]

    private struct Problem: Error, CustomStringConvertible {
        let description: String
    }

    /// Returns nil when it does not work. The wallpaper is then flat.
    static func map(of photo: CGImage) async -> DepthMap? {
        do {
            let file = try await modelFile()
            let model = try MLModel(contentsOf: file)
            return try look(at: photo, with: model)
        } catch {
            print("The wallpaper stays flat: \(error)")
            return nil
        }
    }

    /// The model is 50 MB. Download it the first time, then keep it.
    private static func modelFile() async throws -> URL {
        let disk = FileManager.default
        let folder = disk.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("3D Desktop")
        let ready = folder.appendingPathComponent("Depth.mlmodelc")
        if disk.fileExists(atPath: ready.path) { return ready }

        print("Downloading the depth model (50 MB, only once)...")
        let package = folder.appendingPathComponent("Depth.mlpackage")
        try? disk.removeItem(at: package)
        for file in files {
            guard let address = URL(string: source + file.path) else { throw Problem(description: "bad address") }
            let (download, response) = try await URLSession.shared.download(from: address)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw Problem(description: "could not download \(file.path)")
            }
            if let sha256 = file.sha256 {
                let data = try Data(contentsOf: download, options: .mappedIfSafe)
                let found = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard found == sha256 else { throw Problem(description: "\(file.path) is not the file we expected") }
            }
            let place = package.appendingPathComponent(file.path)
            try disk.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try disk.moveItem(at: download, to: place)
        }
        let built = try await MLModel.compileModel(at: package)
        try disk.moveItem(at: built, to: ready)
        try? disk.removeItem(at: package)
        print("The depth model is ready.")
        return ready
    }

    private static func look(at photo: CGImage, with model: MLModel) throws -> DepthMap {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &made)
        guard let input = made else { throw Problem(description: "no memory") }
        CVPixelBufferLockBaseAddress(input, [])
        let canvas = CGContext(
            data: CVPixelBufferGetBaseAddress(input),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(input),
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
        canvas?.interpolationQuality = .high
        canvas?.draw(photo, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(input, [])

        let question = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: input)])
        guard let answer = try model.prediction(from: question).featureValue(for: "depth")?.imageBufferValue else {
            throw Problem(description: "the model gave no depth")
        }
        return DepthMap(
            raw: try numbers(in: answer),
            width: CVPixelBufferGetWidth(answer),
            height: CVPixelBufferGetHeight(answer)
        )
    }

    private static func numbers(in picture: CVPixelBuffer) throws -> [Float] {
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(picture) else { throw Problem(description: "empty depth") }
        let rowBytes = CVPixelBufferGetBytesPerRow(picture)
        let format = CVPixelBufferGetPixelFormatType(picture)
        var result: [Float] = []
        for y in 0..<CVPixelBufferGetHeight(picture) {
            let row = start + y * rowBytes
            for x in 0..<CVPixelBufferGetWidth(picture) {
                switch format {
                case kCVPixelFormatType_OneComponent16Half:
                    result.append(Float(row.assumingMemoryBound(to: Float16.self)[x]))
                case kCVPixelFormatType_OneComponent32Float:
                    result.append(row.assumingMemoryBound(to: Float.self)[x])
                case kCVPixelFormatType_OneComponent8:
                    result.append(Float(row.assumingMemoryBound(to: UInt8.self)[x]))
                default:
                    throw Problem(description: "unknown depth format \(format)")
                }
            }
        }
        return result
    }
}
