import Foundation

/// Pocket 3 reports may carry a high nibble that is absent from 02/24 writes.
/// Decode independently of zoom limits, which depend on the shooting mode.
public enum PocketFocusMode: String, Codable, CaseIterable, Sendable {
    case single = "AF-S", continuous = "AF-C"

    init?(lensState: [UInt8]) {
        guard lensState.count == PocketLens.reportLength else { return nil }
        switch lensState[0] {
        case 0x01, 0xb1: self = .single
        case 0x02, 0xb2: self = .continuous
        default: return nil
        }
    }

    var commandByte: UInt8 { self == .single ? 1 : 2 }
}

/// Compact Pocket 3 cam_lens_state. Bounds are supplied by the device at
/// the current recording resolution. See docs/studio.md for probe traces.
public struct PocketLens: Equatable, Sendable {
    static let reportLength = 47
    public static let unit = 217.0
    public let factor: Double
    public let range: ClosedRange<Double>
    init?(_ bytes: [UInt8]) {
        guard bytes.count == Self.reportLength else { return nil }
        func word(_ i: Int) -> Double { Double(Int(bytes[i]) | Int(bytes[i+1]) << 8) / Self.unit }
        let low = word(10), high = word(12), current = word(14)
        // Pocket 3 specifications cap digital Video zoom at 4x (1080p).
        guard low == 1, high <= 4, low <= current, current <= high else { return nil }
        factor = current; range = low...high
    }
    func target(_ value: Double) throws -> [UInt8] {
        guard value.isFinite, range.contains(value) else {
            throw PocketError("Requested \(value)×. Choose \(range.lowerBound)…\(range.upperBound)× for this video format.")
        }
        let n = Int((value * Self.unit).rounded())
        return [10,78,UInt8(truncatingIfNeeded: n),UInt8(n >> 8)]
    }
    static func focus(_ point: CGPoint) throws -> [UInt8] {
        guard (0...1).contains(point.x), (0...1).contains(point.y) else {
            throw PocketError("Focus point \(point) is outside the camera image. Use 0…1 for both axes.")
        }
        // 02/30 only. The companion AE metering commands would change exposure.
        return [point.x,point.y].flatMap { axis in
            withUnsafeBytes(of: Float(axis).bitPattern.littleEndian) { Array($0) }
        } + [UInt8](repeating: 0, count: 13)
    }
}

/// Camera indicator units only. This topic has no PCM samples or dB calibration.
public struct PocketMeter: Equatable, Sendable {
    public let level: Int
    public let scale: Int
    init?(_ bytes: [UInt8]) {
        guard bytes.count == 114 else { return nil }
        func word(_ i: Int) -> Int { Int(bytes[i]) << 8 | Int(bytes[i+1]) }
        level = word(2); scale = word(10)
        guard scale == 100, word(12) == scale, level <= scale, word(4) == 3 else { return nil }
    }
}
