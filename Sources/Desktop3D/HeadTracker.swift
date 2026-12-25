import AVFoundation
import QuartzCore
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
    /// Starting and stopping can take a second, so that must not happen on the queue that reads the pictures.
    private let control = DispatchQueue(label: "camera switch", qos: .userInitiated)
    private var isOn = true // only used on the control queue
    private let queue = DispatchQueue(label: "camera", qos: .userInteractive)
    private let findFaces = VNDetectFaceRectanglesRequest()
    private let findEyes = VNDetectFaceLandmarksRequest()
    /// Where your face is in the picture. 0...1, measured from the bottom left corner.
    private var box: CGRect?
    /// Where the eyes are in that box, and how far apart, as a part of its size.
    private var shape: (eyes: CGPoint, gap: Double)?
    private var lastSearch = 0.0
    private var lastEyes = CGPoint.zero
    private var stillFrames = 0
    private var steadyGap: Double?
    private var lastLook = 0.0
    private var frame = 0
    private let realEyeGap = 6.3 // cm, for most adults

    func start(failed: @escaping (String) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { allowed in
            self.control.async {
                let problem = allowed ? self.openCamera() : "Camera access is off. Turn it on for your terminal in System Settings > Privacy & Security > Camera."
                if let problem { DispatchQueue.main.async { failed(problem) } }
            }
        }
    }

    /// Turn the camera off when nobody needs it. The green light next to it then also goes off.
    func turn(on: Bool) {
        control.async {
            self.isOn = on
            guard !self.session.inputs.isEmpty else { return } // it isn't open yet
            if on { self.session.startRunning() } else { self.session.stopRunning() }
        }
        // You may sit somewhere else when it comes back, so start looking from zero.
        lookFromZero()
    }

    /// Call this when the screens changed. The camera can be gone then, for example because it was
    /// in the monitor, or because you closed your MacBook.
    func checkCamera() {
        control.async {
            guard let old = self.session.inputs.first as? AVCaptureDeviceInput,
                  let camera = AVCaptureDevice.default(for: .video),
                  camera.uniqueID != old.device.uniqueID || !old.device.isConnected,
                  let new = try? AVCaptureDeviceInput(device: camera) else { return }
            self.session.beginConfiguration()
            self.session.removeInput(old)
            self.session.sessionPreset = .high // every camera can do this
            for input in [new, old] where self.session.inputs.isEmpty && self.session.canAddInput(input) {
                self.session.addInput(input)
            }
            if self.session.canSetSessionPreset(.hd1280x720) { self.session.sessionPreset = .hd1280x720 }
            self.session.outputs.forEach(self.showUnmirrored)
            self.session.commitConfiguration()
            if self.isOn && !self.session.isRunning { self.session.startRunning() }
        }
        lookFromZero()
    }

    private func lookFromZero() {
        queue.async {
            self.box = nil
            self.shape = nil
            self.steadyGap = nil
            self.stillFrames = 0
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
        showUnmirrored(output)
        session.commitConfiguration()
        if isOn { session.startRunning() }
        return nil
    }

    private func showUnmirrored(_ output: AVCaptureOutput) {
        guard let connection = output.connection(with: .video), connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = false
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let picture = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // When you have been still for 2 seconds, check only every second picture.
        frame += 1
        if stillFrames > 60 && frame % 2 != 0 { return }
        let began = CACurrentMediaTime()
        let size = CGSize(width: CVPixelBufferGetWidth(picture), height: CVPixelBufferGetHeight(picture))
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        let sighting = look(with: VNImageRequestHandler(cvPixelBuffer: picture, options: [:]), size: size, time: time)
        if sighting == nil {
            box = nil
            shape = nil
            steadyGap = nil
        }
        SpeedMeter.shared.look(CACurrentMediaTime() - began)
        if let sighting {
            let moved = hypot(sighting.x - lastEyes.x, sighting.y - lastEyes.y)
            stillFrames = moved < 0.4 ? stillFrames + 1 : 0
            if moved >= 0.4 { lastEyes = CGPoint(x: sighting.x, y: sighting.y) }
        }
        DispatchQueue.main.async { self.onSighting?(sighting, time) }
    }

    /// Searching the whole picture is slow. So do that once a second, and in between only
    /// look at the place where your face was.
    private func look(with camera: VNImageRequestHandler, size: CGSize, time: Double) -> Sighting? {
        if box == nil || time - lastSearch > 1 {
            lastSearch = time
            try? camera.perform([findFaces])
            guard let face = pickFace(findFaces.results ?? []) else { return nil }
            // Correct the place slowly, so the view doesn't jump.
            box = box.map { mix($0, face.boundingBox, 0.25) } ?? face.boundingBox
            shape = nil
        }
        guard let box else { return nil }
        findEyes.inputFaceObservations = [VNFaceObservation(boundingBox: box)]
        try? camera.perform([findEyes])

        // Use the outline of the eyes, not the pupils. Pupils move when you only look around.
        guard let marks = findEyes.results?.first?.landmarks,
              let leftEye = marks.leftEye, let rightEye = marks.rightEye else { return nil }
        let a = middle(leftEye.pointsInImage(imageSize: size))
        let b = middle(rightEye.pointsInImage(imageSize: size))
        let seenGap = Double(hypot(a.x - b.x, a.y - b.y))
        guard seenGap > 8 else { return nil }
        // When you turn your head, your eyes look closer together. That doesn't mean that you
        // moved away, so find out how far you turned, and correct it.
        let nose = marks.noseCrest?.pointsInImage(imageSize: size) ?? []
        let gap = seenGap / cos(turn(eyes: a, b, gap: seenGap, nose: nose))
        follow(CGPoint(x: (a.x + b.x) / 2 / size.width, y: (a.y + b.y) / 2 / size.height), gap: gap / Double(size.width))

        // Your eyes are 6.3 cm apart, so the gap tells us how many cm one pixel is.
        // The gap shakes a bit, so change it slowly.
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

    /// How far your head is turned to the side. The tip of your nose sticks out about 4 cm, so
    /// when you turn, it is no longer in the middle between your eyes.
    private func turn(eyes a: CGPoint, _ b: CGPoint, gap: Double, nose: [CGPoint]) -> Double {
        let acrossX = Double(b.x - a.x) / gap, acrossY = Double(b.y - a.y) / gap
        var tip = 0.0 // how far it is from the line through your eyes
        var side = 0.0
        for point in nose {
            let x = Double(point.x - (a.x + b.x) / 2), y = Double(point.y - (a.y + b.y) / 2)
            let away = abs(y * acrossX - x * acrossY)
            if away > tip {
                tip = away
                side = x * acrossX + y * acrossY
            }
        }
        return min(max(atan(side / gap * realEyeGap / 4), -0.7), 0.7)
    }

    /// Move the box along with the eyes, for the next picture.
    private func follow(_ eyes: CGPoint, gap: Double) {
        guard let old = box else { return }
        guard let shape else {
            self.shape = (CGPoint(x: (eyes.x - old.minX) / old.width, y: (eyes.y - old.minY) / old.height), gap / Double(old.width))
            return
        }
        // When you come closer, your face gets bigger.
        let growth = 1 + (min(max(gap / (shape.gap * Double(old.width)), 0.9), 1.1) - 1) * 0.3
        let width = old.width * CGFloat(growth), height = old.height * CGFloat(growth)
        box = CGRect(x: eyes.x - shape.eyes.x * width, y: eyes.y - shape.eyes.y * height, width: width, height: height)
    }

    /// Stay with the same person. If nobody was there before, take the closest face.
    private func pickFace(_ faces: [VNFaceObservation]) -> VNFaceObservation? {
        guard let box else { return faces.max { $0.boundingBox.width < $1.boundingBox.width } }
        return faces.min { distance($0, box) < distance($1, box) }
    }

    private func distance(_ face: VNFaceObservation, _ box: CGRect) -> CGFloat {
        hypot(face.boundingBox.midX - box.midX, face.boundingBox.midY - box.midY)
    }

    private func mix(_ a: CGRect, _ b: CGRect, _ part: CGFloat) -> CGRect {
        CGRect(
            x: a.minX + (b.minX - a.minX) * part, y: a.minY + (b.minY - a.minY) * part,
            width: a.width + (b.width - a.width) * part, height: a.height + (b.height - a.height) * part
        )
    }

    private func middle(_ points: [CGPoint]) -> CGPoint {
        let count = CGFloat(max(points.count, 1))
        let x = points.map { $0.x }.reduce(0, +)
        let y = points.map { $0.y }.reduce(0, +)
        return CGPoint(x: x / count, y: y / count)
    }
}
