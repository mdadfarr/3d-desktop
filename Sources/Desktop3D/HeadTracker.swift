import AVFoundation
import Vision

/// What the camera saw: how far you are from the middle of the picture, in cm,
/// and how far apart your eyes look, in pixels.
struct Sighting {
    let x: Double
    let y: Double
    let eyeGap: Double
}

/// Finds your eyes in the webcam picture, using Apple's Vision library.
final class HeadTracker: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    /// Called on the main thread, with the time that the camera took the picture.
    /// nil means that no face was found.
    var onSighting: ((Sighting?, Double) -> Void)?

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera")
    private let request = VNDetectFaceLandmarksRequest()
    private var lastFace: CGPoint?
    private var lastEyes = CGPoint.zero
    private var stillFrames = 0
    private var steadyGap: Double?
    private var lastLook = 0.0
    private var frame = 0
    private let realEyeGap = 6.3 // cm, for most adults

    func start(failed: @escaping (String) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { allowed in
            self.queue.async {
                let problem = allowed ? self.openCamera() : "Camera access is off. Turn it on for your terminal in System Settings > Privacy & Security > Camera."
                if let problem { DispatchQueue.main.async { failed(problem) } }
            }
        }
    }

    /// Returns what went wrong, or nil.
    private func openCamera() -> String? {
        // Center Stage moves the picture to follow your face, which would hide your movement.
        AVCaptureDevice.centerStageControlMode = .app
        AVCaptureDevice.isCenterStageEnabled = false

        guard let camera = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input) else { return "No camera found." }
        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { return "The camera can't be read." }
        session.addOutput(output)
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        session.commitConfiguration()
        session.startRunning()
        return nil
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let picture = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // When you have been still for 10 seconds, check only every second picture.
        frame += 1
        if stillFrames > 300 && frame % 2 != 0 { return }
        try? VNImageRequestHandler(cvPixelBuffer: picture, options: [:]).perform([request])
        let size = CGSize(width: CVPixelBufferGetWidth(picture), height: CVPixelBufferGetHeight(picture))
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        let sighting = pickFace(request.results ?? []).flatMap { look(at: $0, size: size, time: time) }
        if sighting == nil { steadyGap = nil }
        if let sighting {
            let moved = hypot(sighting.x - lastEyes.x, sighting.y - lastEyes.y)
            stillFrames = moved < 0.4 ? stillFrames + 1 : 0
            if moved >= 0.4 { lastEyes = CGPoint(x: sighting.x, y: sighting.y) }
        }
        DispatchQueue.main.async { self.onSighting?(sighting, time) }
    }

    /// Stay with the same person. If nobody was there before, take the closest face.
    private func pickFace(_ faces: [VNFaceObservation]) -> VNFaceObservation? {
        let face: VNFaceObservation?
        if let last = lastFace {
            face = faces.min { distance($0, last) < distance($1, last) }
        } else {
            face = faces.max { $0.boundingBox.width < $1.boundingBox.width }
        }
        lastFace = face.map { CGPoint(x: $0.boundingBox.midX, y: $0.boundingBox.midY) }
        return face
    }

    private func distance(_ face: VNFaceObservation, _ point: CGPoint) -> Double {
        hypot(face.boundingBox.midX - point.x, face.boundingBox.midY - point.y)
    }

    private func look(at face: VNFaceObservation, size: CGSize, time: Double) -> Sighting? {
        // Use the outline of the eyes, not the pupils. Pupils move when you only look around.
        guard let marks = face.landmarks, let leftEye = marks.leftEye, let rightEye = marks.rightEye else { return nil }
        let a = middle(leftEye.pointsInImage(imageSize: size))
        let b = middle(rightEye.pointsInImage(imageSize: size))
        let gap = Double(hypot(a.x - b.x, a.y - b.y))
        guard gap > 8 else { return nil }

        // Your eyes are 6.3 cm apart, so the gap tells us how many cm one pixel is.
        // The gap shakes, and gets smaller when you turn your head, so change it slowly.
        let before = steadyGap ?? gap
        let steady = before + (gap - before) * (1 - exp(-min(max(time - lastLook, 0), 0.1) / 0.5))
        steadyGap = steady
        lastLook = time
        let cmPerPixel = realEyeGap / steady
        let right = Double(a.x + b.x - size.width) / 2
        let up = Double(a.y + b.y - size.height) / 2
        return Sighting(
            // The camera faces you, so your left is on its right.
            x: -right * cmPerPixel,
            // Vision measures y from the bottom. We measure from the top.
            y: -up * cmPerPixel,
            eyeGap: gap
        )
    }

    private func middle(_ points: [CGPoint]) -> CGPoint {
        let count = CGFloat(max(points.count, 1))
        let x = points.map { $0.x }.reduce(0, +)
        let y = points.map { $0.y }.reduce(0, +)
        return CGPoint(x: x / count, y: y / count)
    }
}
