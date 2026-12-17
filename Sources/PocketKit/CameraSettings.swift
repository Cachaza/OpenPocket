import Foundation

/// 02/2D reports the *remembered manual* temperature even in automatic mode.
public struct PocketWhiteBalance: Equatable, Sendable {
    public let automatic: Bool
    public let manualKelvin: Int

    init?(reply: ArraySlice<UInt8>) {
        let b = Array(reply)
        guard b.count == 6, b[0] == 0, b[1] == 0 || b[1] == 6,
              b.suffix(3).allSatisfy({ $0 == 0 }),
              CameraSetting.kelvin.contains(Int(b[2]) * CameraSetting.step) else { return nil }
        automatic = b[1] == 0
        manualKelvin = Int(b[2]) * CameraSetting.step
    }
}

/// Separate camera commands from the Core Image grade. See docs/pocket3-controls.md
/// for Osmo Client encodings and Pocket 3 readback measurements.
public enum CameraSetting: Equatable, Sendable {
    case focusMode(PocketFocusMode)
    case automaticWhiteBalance
    case whiteBalance(kelvin: Int)
    case compensation(thirds: Int)
    case manualExposure(Bool)
    case color(PocketColor)
    case iso(Int)
    case shutter(Int)
    case channels(PocketChannels)
    case micMuted(Bool)
    case micGain(Int)

    // Pocket 3 ISO codes 02…09 and reciprocal video speeds from the
    // Osmo Client speed table, constrained below by the current frame rate.
    public static let sensitivities = [50,100,200,400,800,1600,3200,6400]
    public static let shutterSpeeds = [25,30,40,50,60,80,100,125,160,200,250,320,400,500,
                                      640,800,1000,1250,1600,2000,2500,3200,4000,5000,6400,8000]
    public static let gainRange = -12...12 // operator-reported Pocket 3 gain dial endpoints


    static func validateGain(_ gain: Int) throws {
        guard gainRange.contains(gain) else {
            throw PocketError("Received \(gain) dB. Choose a Pocket mic gain between −12 and +12 dB.")
        }
    }

    public static let kelvin = 2000...10000
    public static let step = 100
    public static let thirds = -9...9
    static let evZero = 0x10

    var command: UInt8 {
        switch self {
        case .focusMode: 0x24
        case .compensation: 0x2e
        case .manualExposure: 0x1e
        case .color: 0x42
        case .iso: 0x2a
        case .shutter: 0x28
        case .channels: 0x8e
        case .micMuted, .micGain: 0x9f
        case .automaticWhiteBalance, .whiteBalance: 0x2c
        }
    }

    var query: UInt8? {
        switch self {
        case .compensation, .focusMode: nil // confirmed by their subscribed topics
        case .channels: 0x8e
        default: command + 1
        }
    }

    func payload(current: PocketWhiteBalance?, audio: PocketAudioBlock? = nil) throws -> [UInt8] {
        switch self {
        case .focusMode(let mode): return [mode.commandByte]
        case .manualExposure(let manual): return [manual ? 4 : 1, 0]
        case .color(let color): return [color.rawValue]
        case .iso(let value):
            guard let index = Self.sensitivities.firstIndex(of: value) else {
                throw PocketError("Received ISO \(value). Choose a Pocket ISO from \(Self.sensitivities).")
            }
            return [UInt8(index + 2)]
        case .shutter(let n):
            guard Self.shutterSpeeds.contains(n) else {
                throw PocketError("Received 1/\(n) s. Choose a reciprocal speed from \(Self.shutterSpeeds).")
            }
            return [1, UInt8(truncatingIfNeeded: n), UInt8(n >> 8) | 0x80, 0,0,0,0]
        case .channels(let value): return [1,1,0x20,0,1,value.rawValue]
        case .micMuted, .micGain:
            guard let audio else { throw PocketError("Read the Pocket microphone settings first.") }
            return try audio.patched(self)
        case .automaticWhiteBalance:
            guard let current else { throw PocketError("Refresh the Pocket’s white balance first.") }
            return [0, UInt8(current.manualKelvin / Self.step), 0, 0, 0]
        case .whiteBalance(let k):
            guard Self.kelvin.contains(k), k.isMultiple(of: Self.step) else {
                throw PocketError("Received \(k) K. Choose 2000–10000 K in 100 K steps.")
            }
            return [6, UInt8(k / Self.step), 0, 0, 0]
        case .compensation(let n):
            guard Self.thirds.contains(n) else {
                throw PocketError("Received \(n) thirds of a stop. Choose −9 through +9 (±3 EV).")
            }
            return [UInt8(Self.evZero + n)]
        }
    }

    func matches(_ value: PocketWhiteBalance) -> Bool {
        switch self {
        case .automaticWhiteBalance: value.automatic
        case .whiteBalance(let k): !value.automatic && value.manualKelvin == k
        default: false
        }
    }
}

public enum PocketChannels: UInt8, CaseIterable, Sendable {
    case mono = 1, stereo = 2
    public var label: String { self == .mono ? "Mono" : "Stereo" }

    init?(reply: [UInt8]) {
        guard reply.count == 7, reply.starts(with: [0,0,1,0x20,0,1]) else { return nil }
        self.init(rawValue: reply[6])
    }
}

/// Observed Pocket + single transmitter layout only. Never infer mute from silence.
public struct PocketMicState: Equatable, Sendable {
    public let muted: Bool
    public let gain: Int

    init(muted: Bool, gain: Int) { self.muted = muted; self.gain = gain }

    init?(topic: ArraySlice<UInt8>) {
        guard let bytes = topicData("cam_audio_status_v2", topic), bytes.count == 114,
              bytes[28] == 1, bytes[27] == 10 || bytes[27] == 11 else { return nil }
        self.init(muted: bytes[27] == 11, gain: Int(Int8(bitPattern: bytes[37])))
    }
}

/// GET 02/A0 includes a result byte. SET 02/9F requires all 27 original bytes.
struct PocketAudioBlock {
    let bytes: [UInt8]
    let state: PocketMicState
    init?(reply: [UInt8]) {
        guard reply.count == 28, reply[0] == 0 else { return nil }
        bytes = Array(reply.dropFirst())
        guard bytes[17] == 0x90 || bytes[17] == 0x92 else { return nil }
        state = PocketMicState(muted: bytes[17] == 0x92, gain: Int(Int8(bitPattern: bytes[19])))
    }

    func patched(_ setting: CameraSetting) throws -> [UInt8] {
        var next = bytes
        switch setting {
        case .micMuted(let muted): next[17] = muted ? 0x92 : 0x90
        case .micGain(let gain):
            try CameraSetting.validateGain(gain)
            next[19] = UInt8(bitPattern: Int8(gain))
        default: throw PocketError("Choose Pocket mute or gain.")
        }
        return next
    }
}
