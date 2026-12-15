import Foundation

public enum PocketColor: UInt8, CaseIterable, Sendable {
    case normal = 0, hlg = 0x3c, dLogM = 0x3d
    public var label: String {
        switch self { case .normal: "Normal"; case .hlg: "HLG"; case .dLogM: "D-Log M" }
    }
}

public struct PocketVideoFormat: Equatable, Sendable {
    public let name: String
    public let fps: Int

    init?(reply: [UInt8]) {
        // Pocket 3 Video format survey, Osmo Client §7.2.
        let names: [UInt8:String] = [0x10:"4K",0x2d:"2.7K",0x0a:"1080p",
            0x69:"1080p square",0x6a:"2160p square",0x6b:"3K square",
            0x42:"1080p portrait",0x43:"2.7K portrait",0x6c:"3K portrait"]
        let rates: [UInt8:Int] = [1:24,2:25,3:30,4:48,5:50,6:60]
        guard reply.count == 6, reply[0] == 0, let name = names[reply[1]], let fps = rates[reply[2]] else { return nil }
        self.name = name; self.fps = fps
    }
}

public struct PocketVideoStatus: Equatable, Sendable {
    public enum State: Int, Sendable {
        case idle, starting, recording, stopping
        public var label: String {
            switch self { case .idle: "Idle"; case .starting: "Starting"; case .recording: "Recording"; case .stopping: "Stopping" }
        }
    }
    public let mode: UInt8
    public let isVideo: Bool
    public let state: State
    public let writing: Bool
    public let elapsed: Int
    public let storage: CameraStorage?
    public var canStart: Bool { isVideo && state == .idle && !writing && (storage?.seconds ?? 0) > 0 && (storage?.freeMiB ?? 0) > 0 }
    public var canStop: Bool { isVideo && state == .recording }

    init?(push: ArraySlice<UInt8>) {
        guard push.count >= 58 else { return nil }
        let b = Array(push)
        state = State(rawValue: Int(b[0] >> 6))!
        mode = b[57]
        isVideo = mode == 1 && b[4] == 1 && b[3] & 0x40 == 0
        writing = b[2] & 8 != 0 || b[0] & 0x38 != 0
        // Pocket 3 stores unrelated metadata at byte 32. Only 29–30 are elapsed seconds.
        elapsed = Int(b[29]) | Int(b[30]) << 8
        storage = isVideo ? CameraStorage(status: push) : nil
    }
}
