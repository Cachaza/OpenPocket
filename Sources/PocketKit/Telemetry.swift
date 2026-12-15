import Foundation

/// Passive Pocket 3 DUML v1 telemetry. No pairing, control writes or speculative offsets.
public enum Telemetry: Equatable, Sendable {
    case tracking(CameraTracking)
    case battery(Int)
    case recording(Bool)
    case transition
    case storage(CameraStorage)
    case exposure(CameraExposure)
}

func topicData(_ key: String, _ topic: ArraySlice<UInt8>) -> [UInt8]? {
    let name = Array(key.utf8), bytes = Array(topic)
    func word(_ i: Int) -> Int { Int(bytes[i]) | (Int(bytes[i+1]) << 8) }
    // Osmo Client §8.3. Topic name at offset 15, six reserved bytes, u16 length.
    let reserved = 15 + name.count, data = reserved + 8
    guard bytes.count >= data, bytes.starts(with: [2,6,0,0]),
          word(13) == name.count, bytes[15..<reserved].elementsEqual(name),
          bytes[reserved..<(data-2)].allSatisfy({ $0 == 0 }),
          word(data-2) == bytes.count - data else { return nil }
    return Array(bytes.dropFirst(data))
}

/// A named 00/99 cam_expo_param push. Only accept the published layout
/// (Osmo Client protocol §§7.1, 8.3), never search arbitrary packets for ISO.
public struct CameraExposure: Equatable, Sendable {
    public let iso: UInt32
    public let compensationThirds: Int?
    public let shutterSeconds: Double
    public let shutterLabel: String

    public init?(topic: ArraySlice<UInt8>) {
        guard let bytes = topicData("cam_expo_param", topic), bytes.count >= 22 else { return nil }
        func word(_ i: Int) -> Int { Int(bytes[i]) | (Int(bytes[i+1]) << 8) }
        let offset = Int(bytes[6]) - CameraSetting.evZero
        compensationThirds = CameraSetting.thirds.contains(offset) ? offset : nil
        iso = UInt32(word(16)) | (UInt32(word(18)) << 16)
        let shutter = word(20)
        let units = shutter & 0x7fff
        guard iso > 0, iso != UInt32.max, units > 0, shutter != 0xffff else { return nil }
        let reciprocal = shutter & 0x8000 != 0
        shutterSeconds = reciprocal ? 1 / Double(units) : Double(units)
        shutterLabel = (reciprocal ? "1/" : "") + String(units) + " s"
    }
}

/// Pocket 3 extended camera status from the public 02/80 field survey.
/// Keep the SD estimate distinct from the recording folder on this Mac.
public struct CameraStorage: Equatable, Sendable {
    public let totalMiB: UInt32
    public let freeMiB: UInt32
    public let seconds: Int

    public init?(status: ArraySlice<UInt8>) {
        // Only the extended 58-byte layout has a documented mode ID.
        guard status.count >= 58 else { return nil }
        let start = status.startIndex
        func decode(_ offset: Int, bytes: Int) -> UInt32 {
            (0..<bytes).reduce(0) { $0 | UInt32(status[start + offset + $1]) << ($1 * UInt8.bitWidth) }
        }
        totalMiB = decode(5, bytes: 4)
        freeMiB = decode(9, bytes: 4)
        seconds = Int(decode(17, bytes: 4))
        guard totalMiB > 0, totalMiB != UInt32.max, freeMiB <= totalMiB, seconds != UInt16.max, seconds != UInt32.max,
              status[start + 57] == 1 else { return nil } // Video mode
    }
}

public enum TrackingSelectionError: LocalizedError {
    case invalidRegion
    public var errorDescription: String? { "Choose a region inside the camera frame with a nonzero request ID." }
}

public struct TelemetryDecoder {
    private var bytes: [UInt8] = []
    public init() {}

    // DUML reflected CRCs. See docs/interoperability.md for the public wire references.
    static func checksum<T: FixedWidthInteger & UnsignedInteger>(_ input: ArraySlice<UInt8>, seed: T, polynomial: T) -> T {
        input.reduce(seed) { state, byte in
            var value = state ^ T(byte)
            for _ in 0..<UInt8.bitWidth {
                let carry = value & 1
                value >>= 1
                if carry != 0 { value ^= polynomial }
            }
            return value
        }
    }

    public static let trackingQuery = trackingStatus(sequence: 1)

    public static func trackingStatus(sequence: UInt16) -> Data {
        cameraPacket(sequence: sequence, command: 0xa5, payload: [0])
    }

    /// The SET payload has a three-byte action, a nonzero request ID and
    /// normalized center X/Y, width and height. Clearing uses 21 zero bytes.
    public static func trackingSelection(_ target: CGRect?, sequence: UInt16) throws -> Data {
        var payload = [UInt8](repeating: 0, count: 21)
        if let target {
            guard sequence != 0, target.size.width > 0, target.size.height > 0,
                  CGRect(x: 0, y: 0, width: 1, height: 1).contains(target),
                  [target.midX, target.midY, target.width, target.height].allSatisfy(\.isFinite)
            else { throw TrackingSelectionError.invalidRegion }
            payload[0] = 1
            payload[3] = UInt8(truncatingIfNeeded: sequence)
            payload[4] = UInt8(sequence >> 8)
            for (index, field) in [target.midX, target.midY, target.width, target.height].enumerated() {
                let start = 5 + index * MemoryLayout<Float>.size
                withUnsafeBytes(of: Float(field).bitPattern.littleEndian) { data in
                    payload.replaceSubrange(start..<(start + data.count), with: data)
                }
            }
        }
        return cameraPacket(sequence: sequence, command: 0xa6, payload: payload)
    }

    static func cameraPacket(sequence: UInt16, command: UInt8, payload: [UInt8], receiver: UInt8 = 1, group: UInt8 = 2, flags: UInt8 = 0x40) -> Data {
        // These short commands fit in the low length byte of a DUML v1 frame.
        var bytes: [UInt8] = [0x55, UInt8(13 + payload.count), 4]
        bytes.append(checksum(bytes[...], seed: UInt8(0x77), polynomial: 0x8c))
        bytes += [2,receiver,UInt8(truncatingIfNeeded: sequence),UInt8(sequence >> 8),flags,group,command]
        bytes += payload
        let tail = checksum(bytes[...], seed: UInt16(0x3692), polynomial: 0x8408)
        return Data(bytes + [UInt8(truncatingIfNeeded: tail),UInt8(tail >> 8)])
    }

    public mutating func receive(_ data: Data) -> [Telemetry] {
        bytes.append(contentsOf: data)
        var results = [Telemetry]()
        while let start = bytes.firstIndex(of: 0x55) {
            bytes.removeFirst(start)
            guard bytes.count >= 4 else { return results }
            let length = Int(bytes[1]) | (Int(bytes[2] & 3) << 8)
            guard bytes[2] >> 2 == 1, length >= 13,
                  Self.checksum(bytes[..<3], seed: UInt8(0x77), polynomial: 0x8c) == bytes[3]
            else { bytes.removeFirst(); continue }
            guard bytes.count >= length else { return results }
            let end = length - 2
            let expected = UInt16(bytes[end]) | UInt16(bytes[end + 1]) << 8
            guard Self.checksum(bytes[..<end], seed: UInt16(0x3692), polynomial: 0x8408) == expected
            else { bytes.removeFirst(); continue }
            let payload = bytes[11..<end]
            switch (bytes[9], bytes[10]) {
            case (0x02, 0x89):
                if let state = CameraTracking(push: payload) { results.append(.tracking(state)) }
            case (0x02, 0xa5) where bytes[8] & 0x80 != 0:
                if let state = CameraTracking(reply: payload) { results.append(.tracking(state)) }
            case (0x00, 0x99):
                if let info = CameraExposure(topic: payload) { results.append(.exposure(info)) }
            case (0x0d, 0x02) where payload.count > 20:
                let level = Int(payload[payload.startIndex + 20])
                if level <= 100 { results.append(.battery(level)) }
            case (0x02, 0x80):
                switch payload.first {
                case 0x01: results.append(.recording(false))
                case 0x81: results.append(.recording(true))
                case 0x41, 0xc1: results.append(.transition)
                default: break
                }
                if let storage = CameraStorage(status: payload) { results.append(.storage(storage)) }
            default: break
            }
            bytes.removeFirst(length)
        }
        bytes.removeAll(keepingCapacity: true)
        return results
    }
}
