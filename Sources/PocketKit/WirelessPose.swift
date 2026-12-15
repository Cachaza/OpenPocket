import Foundation

/// Pocket 3 compact 04/05 attitude. Angles in tenths of a degree. Tilt is
/// relative to the native pitch wrap, independent of the handle's roll.
/// See docs/wireless-framing.md for measured layout and reach constraints.
public struct WirelessPose: Equatable, Sendable {
    public let pan: Int
    public let tilt: Int
    public let follow: Bool
    let nativePitch: Int
    public static let freshness = 0.3 // OpenCine DJI feedback age, three observed reports.
    public static let panRange = -480...580
    public static let tiltRange = -440...700

    init?(attitude: ArraySlice<UInt8>) {
        guard attitude.count == 49 else { return nil }
        let b = Array(attitude)
        func signed(_ i: Int) -> Int { Int(Int16(bitPattern: UInt16(b[i]) | UInt16(b[i+1]) << 8)) }
        pan = signed(4)
        nativePitch = signed(0)
        tilt = (nativePitch < 0 ? -1800 : 1800) - nativePitch
        follow = b[6] >> 6 == 2
    }

    public var canAim: Bool { follow && Self.panRange.contains(pan) && Self.tiltRange.contains(tilt) }

    public func duration(pan x: Int, tilt y: Int) throws -> TimeInterval {
        let bytes = try target(pan: x, tilt: y)
        return Double(bytes[7]) / 10
    }

    func target(pan x: Int, tilt y: Int) throws -> [UInt8] {
        guard follow else { throw PocketError("Choose Follow or Tilt Locked on the Pocket before manual aiming.") }
        guard canAim, Self.panRange.contains(x), Self.tiltRange.contains(y) else {
            throw PocketError("From \(Double(pan)/10)°, \(Double(tilt)/10)° to \(Double(x)/10)°, \(Double(y)/10)°. Keep both positions within pan −48…58° and tilt −44…70°. Reposition the handle if needed.")
        }
        // Keep the compact layout's pitch continuous across the ±180° wrap.
        // Match the measured 0.5 s trial for small steps. Allow 0.1 s per
        // 2 degrees on larger moves, following the published level guidance.
        let ticks = max(5, (max(abs(x-pan),abs(y-tilt)) + 19) / 20)
        func pair(_ value: Int) -> [UInt8] { [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)] }
        return pair(x) + [0,0] + pair(nativePitch + tilt - y) + [5, UInt8(ticks)]
    }
}
