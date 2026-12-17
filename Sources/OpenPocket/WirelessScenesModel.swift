import Foundation
import CryptoKit
import PocketKit

/// Wireless angles are joint tenths, independent of USB arcseconds and calibration.
struct WirelessFrame: Codable, Equatable {
    let pan: Int
    let tilt: Int
    let zoom: Double?
    let format: String
    let fps: Int

    var description: String {
        String(format: "%.1f° / %.1f°", Double(pan)/10, Double(tilt)/10)
            + (zoom.map { String(format: " · %.2f×", $0) } ?? "")
    }

    var valid: Bool {
        WirelessPose.panRange.contains(pan) && WirelessPose.tiltRange.contains(tilt)
            && (zoom.map { $0.isFinite && $0 >= 1 } ?? true)
    }

    func sameFormat(_ other: Self) -> Bool { format == other.format && fps == other.fps }

    func closeAngles(_ other: Self) -> Bool {
        // The small pan-and-return tests read back one encoder tick either side.
        valid && other.valid && abs(pan-other.pan) <= 1 && abs(tilt-other.tilt) <= 1
    }

    func sameReading(as earlier: Self?) -> Bool {
        guard let earlier, (zoom == nil) == (earlier.zoom == nil) else { return false }
        return matches(earlier)
    }

    func matches(_ other: Self) -> Bool {
        sameFormat(other) && closeAngles(other) && matchesZoom(other)
    }

    func matchesZoom(_ other: Self) -> Bool {
        guard let zoom else { return true }
        // Compare in native ticks. Binary fractions can round a one-tick
        // difference just above the tolerance when subtracted in factors.
        guard let actual = other.zoom else { return false }
        return abs((actual * PocketLens.unit).rounded() - (zoom * PocketLens.unit).rounded()) <= 1
    }
}

/// A snapshot of active native controls. Auto uses EV, never a transient ISO.
struct WirelessSettings: Codable, Equatable {
    enum Exposure: Codable, Equatable {
        case auto(thirds: Int)
        case manual(iso: Int, shutter: Int)
    }
    struct Mic: Codable, Equatable {
        let gain: Int
        let muted: Bool
    }
    let colour: UInt8
    let exposure: Exposure
    let kelvin: Int?  // nil means automatic
    let channels: UInt8
    let mic: Mic?
    var focusMode: PocketFocusMode? = nil  // Older scenes leave autofocus alone.

    static func read(_ receiver: StatusReceiver) throws -> Self {
        guard let colour = receiver.color, let channels = receiver.channels,
              let wb = receiver.balance, let light = receiver.wifiReading else {
            throw PocketError("Refresh Camera and wait for colour, audio, exposure and white balance.")
        }
        let exposure: Exposure
        switch receiver.exposureMode {
        case "Manual":
            guard let speed = CameraSetting.shutterSpeeds.first(where: { 1 / Double($0) == light.shutterSeconds }) else {
                throw PocketError("Received \(light.shutterLabel). Choose a supported shutter speed in Camera before saving.")
            }
            exposure = .manual(iso: Int(light.iso), shutter: speed)
        case "Automatic":
            guard let ev = light.compensationThirds else { throw PocketError("Wait for a camera EV reading.") }
            exposure = .auto(thirds: ev)
        default: throw PocketError("Refresh the exposure mode in Camera.")
        }
        return Self(colour: colour.rawValue, exposure: exposure, kelvin: wb.automatic ? nil : wb.manualKelvin,
                    channels: channels.rawValue, mic: receiver.pocketMic.map { Mic(gain: $0.gain, muted: $0.muted) },
                    focusMode: receiver.focusMode)
    }

    var summary: String {
        var items = [PocketColor(rawValue: colour)?.label ?? "Unknown colour"]
        switch exposure {
        case .auto(let n): items.append(String(format: "Auto %+.2f EV", Double(n)/3))
        case .manual(let iso, let shutter): items.append("ISO \(iso) · 1/\(shutter) s")
        }
        items.append(kelvin.map { "\($0) K" } ?? "Auto WB")
        if let focusMode { items.append(focusMode.rawValue) }
        items.append(PocketChannels(rawValue: channels)?.label ?? "Unknown audio")
        if let mic { items.append(mic.muted ? "Muted" : "\(mic.gain) dB") }
        return items.joined(separator: " · ")
    }

    /// Validate every field before any write, even for JSON loaded from disk.
    func changes(from current: Self, fps: Int) throws -> [CameraSetting] {
        guard let profile = PocketColor(rawValue: colour), let mix = PocketChannels(rawValue: channels) else {
            throw PocketError("Unknown Pocket colour or audio profile. Save the preset again.")
        }
        var result: [CameraSetting] = []
        let profileChanged = current.colour != colour
        if profileChanged { result.append(.color(profile)) }
        let wasManual: Bool
        if case .manual = current.exposure { wasManual = true } else { wasManual = false }
        switch exposure {
        case .manual(let iso, let shutter):
            guard CameraSetting.sensitivities.contains(iso) else {
                throw PocketError("Received ISO \(iso). Choose a supported ISO from \(CameraSetting.sensitivities) in Camera.")
            }
            let speeds = CameraSetting.shutterSpeeds.filter { $0 >= fps }
            guard speeds.contains(shutter) else {
                throw PocketError("Received 1/\(shutter) s at \(fps) fps. Choose a reciprocal speed from \(speeds).")
            }
            if !wasManual { result.append(.manualExposure(true)) }
            if current.exposure != exposure || profileChanged { result += [.iso(iso), .shutter(shutter)] }
        case .auto(let thirds):
            guard CameraSetting.thirds.contains(thirds) else {
                throw PocketError("Received \(thirds) EV thirds. Choose −9…9 in Auto.")
            }
            if wasManual { result.append(.manualExposure(false)) }
            if current.exposure != exposure || profileChanged { result.append(.compensation(thirds: thirds)) }
        }
        if let kelvin, !CameraSetting.kelvin.contains(kelvin) || !kelvin.isMultiple(of: CameraSetting.step) {
            throw PocketError("Received \(kelvin) K. Choose 2000…10000 K in 100 K steps.")
        }
        if current.kelvin != kelvin || profileChanged {
            result.append(kelvin.map { .whiteBalance(kelvin: $0) } ?? .automaticWhiteBalance)
        }
        if let focusMode {
            guard let active = current.focusMode else { throw PocketError("Wait for an autofocus report before recalling this preset.") }
            if active != focusMode { result.append(.focusMode(focusMode)) }
        }
        if current.channels != channels { result.append(.channels(mix)) }
        if let mic {
            guard let active = current.mic else {
                throw PocketError("This preset uses transmitter controls. Connect the transmitter and wait for a mic report.")
            }
            guard CameraSetting.gainRange.contains(mic.gain) else {
                throw PocketError("Received \(mic.gain) dB. Choose a mic gain from −12…12 dB.")
            }
            if mic.muted && !active.muted { result.append(.micMuted(true)) }
            if mic.gain != active.gain { result.append(.micGain(mic.gain)) }
            if !mic.muted && active.muted { result.append(.micMuted(false)) }
        }
        return result
    }
}

struct WirelessScene: Identifiable, Codable, Equatable {
    let id: UUID
    let name: String
    let frame: WirelessFrame
    let thumbnail: Data
    let settings: WirelessSettings?
}

struct WirelessSceneBook: Codable, Equatable {
    let identity: String
    var scenes: [WirelessScene] = []
    var automatic = false
    var last: WirelessFrame?

    static func key(_ name: String) throws -> String {
        let prefix = "osmopocket3-"
        guard name.lowercased().hasPrefix(prefix), name.count > prefix.count else {
            throw PocketError("Could not identify the Pocket. Check its Wi-Fi name and reconnect.")
        }
        return SHA256.hash(data: Data(name.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func load(identity: String, folder: URL) throws -> Self {
        let path = folder.appending(path: identity + ".json")
        guard FileManager.default.fileExists(atPath: path.path) else { return Self(identity: identity) }
        let book = try JSONDecoder().decode(Self.self, from: Data(contentsOf: path))
        guard book.identity == identity, book.last?.valid != false, book.scenes.allSatisfy({ $0.frame.valid }) else {
            throw PocketError("Wireless scene identity or angles changed. Back up this scene file and check the camera before reusing it.")
        }
        return book
    }

    func save(folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: folder.appending(path: identity + ".json"), options: .atomic)
    }
}
