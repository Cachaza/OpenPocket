import Foundation
import Vision

struct DiskEstimate {
    private var first: (bytes: Int, duration: Double)?
    private var lastBytes = 0
    private var rate: Double?
    var hasEstimate: Bool { rate != nil }

    // QuickTime can leave the file at its header size for several seconds.
    // Infer a rate only across actual growth and freeze it between flushes.
    mutating func observe(free: Int64, bytes: Int, duration: Double) -> Int? {
        guard free >= 0, bytes > 0, duration.isFinite, duration > 0 else { return nil }
        guard let first, bytes >= lastBytes, duration > first.duration else {
            self.first = (bytes, duration); lastBytes = bytes; rate = nil
            return nil
        }
        if bytes > lastBytes {
            rate = Double(bytes - first.bytes) / (duration - first.duration)
            lastBytes = bytes
        }
        guard let rate else { return nil }
        return Int(exactly: (Double(free) / rate).rounded(.down))
    }

    static func measure(_ url: URL) -> (free: Int64, bytes: Int)? {
        // URLResourceValues caches file length on a reused URL. Read the
        // live inode and request fresh volume metadata on each sample.
        let fresh = URL(fileURLWithPath: url.path)
        guard let fields = try? FileManager.default.attributesOfItem(atPath: url.path),
              let bytes = fields[.size] as? NSNumber,
              let free = try? fresh.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage else { return nil }
        return (free, bytes.intValue)
    }
}

enum HandCue: String {
    case start = "Two fingers · Start", stop = "Open hand · Stop"

    static func recognize(_ hand: VNHumanHandPoseObservation, size: CGSize) throws -> HandCue? {
        let joints = try hand.recognizedPoints(.all)
        guard let wrist = joints[.wrist], wrist.confidence > 0 else { return nil }
        func distance(_ point: CGPoint) -> CGFloat { hypot((point.x - wrist.location.x) * size.width, (point.y - wrist.location.y) * size.height) }
        let fingers: [(VNHumanHandPoseObservation.JointName,VNHumanHandPoseObservation.JointName)] = [
            (.indexPIP,.indexTip),(.middlePIP,.middleTip),(.ringPIP,.ringTip),(.littlePIP,.littleTip)]
        var open: [Bool] = []
        for (middle, tip) in fingers {
            guard let m = joints[middle], let t = joints[tip], m.confidence > 0, t.confidence > 0 else { return nil }
            open.append(distance(t.location) > distance(m.location))
        }
        if open == [true,true,false,false] { return .start }
        if open.allSatisfy({ $0 }) { return .stop }
        return nil
    }
}

struct GestureGate {
    // Require one visible second of intent (one whole recording clock tick).
    // A held hand cannot retrigger until it leaves the recognized pose.
    static let hold: TimeInterval = 1
    private var evidence = 0.0
    private var last: TimeInterval?
    private var fired = false
    private(set) var current: HandCue?
    mutating func receive(_ cue: HandCue?, at time: TimeInterval) -> HandCue? {
        defer { last = time }
        let delta = time - (last ?? time)
        guard delta >= 0, delta < Self.hold else { self = GestureGate(); return nil }
        // A missing frame costs as much time as a positive observation
        // contributes. A different sign must earn the full hold independently.
        guard let cue else {
            evidence = max(0, evidence - delta)
            if evidence == 0 { current = nil; fired = false }
            return nil
        }
        if current != cue { current = cue; evidence = 0; return nil }
        guard !fired else { evidence = Self.hold; return nil }
        evidence += delta
        if evidence >= Self.hold { fired = true; return cue }
        return nil
    }
}
