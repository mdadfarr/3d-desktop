import Foundation

/// Measures how fast everything is. It writes one line to `.build/speed.txt` every second, and
/// after every click on a window. It writes only times, nothing about your windows.
final class SpeedMeter: @unchecked Sendable {
    static let shared = SpeedMeter()

    private struct Numbers {
        var movingTime = 0.0, drawn = 0, longestGap = 0.0
        var work = 0.0, longestWork = 0.0, ticks = 0
        var chip = 0.0, chipCount = 0
        var look = 0.0, looks = 0
        var pictures = 0, samePictures = 0
    }

    private let lock = NSLock()
    private var numbers = Numbers()
    private var wasWanted = false
    // Only used on the disk queue.
    private let disk = DispatchQueue(label: "speed log", qos: .utility)
    private var file: FileHandle?
    private var written = 0
    private var lastProcessor = 0.0
    private var lastReport = Date()
    private var sharp = 1.0

    var sharpness: Double {
        get { change { _ in sharp } }
        set { change { _ in sharp = newValue } }
    }

    /// Called at every screen refresh. `wanted` means that there was something new to draw.
    func tick(gap: Double, wanted: Bool, isDrawn: Bool, work: Double) {
        change { numbers in
            if wanted && wasWanted && gap < 1 {
                numbers.movingTime += gap
                numbers.longestGap = max(numbers.longestGap, gap)
                if isDrawn { numbers.drawn += 1 }
            }
            wasWanted = wanted
            numbers.ticks += 1
            numbers.work += work
            numbers.longestWork = max(numbers.longestWork, work)
        }
    }

    func chip(_ time: Double) {
        change { $0.chip += time; $0.chipCount += 1 }
    }

    func look(_ time: Double) {
        change { $0.look += time; $0.looks += 1 }
    }

    func picture() {
        change { $0.pictures += 1 }
    }

    /// A picture that was the same as the last one, so we didn't use it.
    func samePicture() {
        change { $0.samePictures += 1 }
    }

    /// Call this once a second. Returns a short text for the settings.
    func report() -> String {
        let now = change { numbers in
            defer { numbers = Numbers() }
            return numbers
        }
        let date = Date()
        let seconds = max(date.timeIntervalSince(lastReport), 0.1)
        lastReport = date
        let processor = SpeedMeter.processorTime()
        let load = (processor - lastProcessor) / seconds * 100
        lastProcessor = processor

        let speed = now.movingTime > 0.1 ? "\(Int((Double(now.drawn) / now.movingTime).rounded())) fps" : "resting"
        let work = now.work / Double(max(now.ticks, 1))
        let chip = now.chip / Double(max(now.chipCount, 1))
        let look = now.look / Double(max(now.looks, 1))
        var parts: [String] = [date.formatted(date: .omitted, time: .standard), speed]
        parts.append("longest gap " + milliseconds(now.longestGap))
        parts.append("app " + milliseconds(work) + ", worst " + milliseconds(now.longestWork))
        parts.append("chip " + milliseconds(chip) + " x \(now.chipCount)")
        parts.append("sharpness \(Int(sharpness * 100))%")
        parts.append("camera " + milliseconds(look) + " x \(now.looks)")
        parts.append("window pictures \(now.pictures) new, \(now.samePictures) same")
        parts.append("processor \(Int(load))%")
        parts.append("memory \(SpeedMeter.memory()) MB")
        parts.append("heat \(ProcessInfo.processInfo.thermalState.rawValue)")
        write(parts.joined(separator: " | "))
        return speed
    }

    /// Add one line to the file. It starts again after an hour, so it never gets big.
    func write(_ line: String) {
        disk.async {
            if self.file == nil || self.written >= 3600 {
                guard FileManager.default.createFile(atPath: ".build/speed.txt", contents: nil) else { return }
                self.file = FileHandle(forWritingAtPath: ".build/speed.txt")
                self.written = 0
            }
            try? self.file?.write(contentsOf: Data((line + "\n").utf8))
            self.written += 1
        }
    }

    private func milliseconds(_ time: Double) -> String {
        String(format: "%.1f ms", time * 1000)
    }

    /// How many seconds the processor has worked for this app.
    private static func processorTime() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
        let system = Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
        return user + system
    }

    private static func memory() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { numbers in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), numbers, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_000_000) : 0
    }

    @discardableResult
    private func change<T>(_ update: (inout Numbers) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return update(&numbers)
    }
}
