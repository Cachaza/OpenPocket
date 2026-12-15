import Foundation

public struct Shot: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var pose: Pose
    public var thumbnail: Data
    public init(name: String, pose: Pose, thumbnail: Data) {
        self.name = name; self.pose = pose; self.thumbnail = thumbnail
    }
}

public struct ShotBook: Codable, Equatable, Sendable {
    public let identity: String?
    public let limits: Limits
    public var shots: [Shot] = []
    public var last: Pose?
    public var automatic = false
    public var reversePan = false
    public var reverseTilt = false
    public init(identity: String?, limits: Limits) {
        self.identity = identity; self.limits = limits
    }
    public func automaticTarget(for device: String?, ranges: Limits) -> Pose? {
        guard automatic, device != nil, device == identity, ranges == limits, let last, ranges.contains(last) else { return nil }
        return last
    }
    public static func load(at url: URL, identity: String?, limits: Limits) throws -> ShotBook {
        guard FileManager.default.fileExists(atPath: url.path) else { return ShotBook(identity: identity, limits: limits) }
        let book = try JSONDecoder().decode(ShotBook.self, from: Data(contentsOf: url))
        guard book.identity == identity, book.limits == limits else {
            throw PocketError("Camera identity or limits changed. Back up the shot file and recheck framing before reuse.")
        }
        return book
    }
    public func save(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

public struct Motion: Sendable {
    public let frames: [Pose]
    public let secondsPerLeg: Double
    public init(frames: [Pose], secondsPerLeg: Double) throws {
        guard frames.count >= 2, secondsPerLeg.isFinite, secondsPerLeg > 0 else {
            throw PocketError("A move needs at least two positions and positive time per leg. Received \(frames.count) positions and \(secondsPerLeg)s.")
        }
        self.frames = frames; self.secondsPerLeg = secondsPerLeg
    }
    public var duration: Double { Double(frames.count - 1) * secondsPerLeg }
    public func position(at time: Double) -> Pose {
        if time <= 0 { return frames[0] }
        if time >= duration { return frames.last! }
        let progress = time / secondsPerLeg
        let index = min(Int(progress), frames.count - 2)
        let f = progress - Double(index)
        // Cubic smoothstep gives zero endpoint velocity at keyframes.
        return frames[index].interpolated(to: frames[index + 1], fraction: f * f * (3 - 2 * f))
    }
}
