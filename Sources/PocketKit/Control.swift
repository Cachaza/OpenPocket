import Foundation
import CryptoKit
import PocketUSB

public struct PocketError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

public struct Pose: Codable, Equatable, Sendable {
    public var pan, tilt, zoom: Int
    public init(pan: Int, tilt: Int, zoom: Int) {
        self.pan = pan; self.tilt = tilt; self.zoom = zoom
    }
    public static let unitsPerDegree = 3600
    public func interpolated(to other: Pose, fraction: Double) -> Pose {
        func mix(_ a: Int, _ b: Int) -> Int {
            Int((Double(a) + (Double(b) - Double(a)) * min(1, max(0, fraction))).rounded())
        }
        return Pose(pan: mix(pan, other.pan), tilt: mix(tilt, other.tilt), zoom: mix(zoom, other.zoom))
    }
}

public struct Limits: Equatable, Codable, Sendable {
    public let min, max, step, home: Pose
    public init(min: Pose, max: Pose, step: Pose, home: Pose) throws {
        self.min = min; self.max = max; self.step = step; self.home = home
        guard step.pan > 0, step.tilt > 0, step.zoom > 0, contains(home) else {
            throw PocketError("Invalid camera ranges or default position. Reconnect in Webcam mode.")
        }
    }
    public func contains(_ p: Pose) -> Bool {
        p.pan >= min.pan && p.pan <= max.pan && p.tilt >= min.tilt && p.tilt <= max.tilt &&
        p.zoom >= min.zoom && p.zoom <= max.zoom
    }
    public func validate(_ p: Pose) throws {
        guard contains(p) else {
            throw PocketError("Requested \(p). Limits \(min) through \(max). Reframe before saving or recalling this shot.")
        }
    }
    public func near(_ a: Pose, _ b: Pose) -> Bool {
        // The repeat/relaunch probes observed 360 raw units of idle drift and a one-unit zoom discrepancy.
        abs(a.pan - b.pan) <= Swift.min(step.pan - 1, 360) &&
        abs(a.tilt - b.tilt) <= Swift.min(step.tilt - 1, 360) && abs(a.zoom - b.zoom) <= step.zoom
    }
    public func nudged(_ p: Pose, horizontal: Int, vertical: Int) -> Pose {
        Pose(pan: Swift.min(max.pan, Swift.max(min.pan, p.pan + horizontal * step.pan)),
             tilt: Swift.min(max.tilt, Swift.max(min.tilt, p.tilt + vertical * step.tilt)), zoom: p.zoom)
    }
}

public enum UVC {
    public static func encodePT(_ p: Pose) throws -> [UInt8] {
        try [p.pan, p.tilt].flatMap { value in
            guard let raw = Int32(exactly: value) else {
                throw PocketError("PT value \(value) outside signed 32-bit range \(Int32.min)...\(Int32.max). Check device units.")
            }
            return withUnsafeBytes(of: raw.littleEndian) { Array($0) }
        }
    }
    public static func encodeZoom(_ z: Int) throws -> [UInt8] {
        guard let raw = UInt16(exactly: z) else {
            throw PocketError("Zoom \(z) outside 0...\(UInt16.max). Check raw zoom units.")
        }
        return withUnsafeBytes(of: raw.littleEndian) { Array($0) }
    }
    public static func decode(pt: [UInt8], zoom: [UInt8]) throws -> Pose {
        guard pt.count == 8, zoom.count == 2 else {
            throw PocketError("Expected 8 PT bytes and 2 zoom bytes, received \(pt.count) and \(zoom.count). Reconnect camera.")
        }
        func signed(_ offset: Int) -> Int {
            Int(Int32(littleEndian: pt.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: Int32.self) }))
        }
        return Pose(pan: signed(0), tilt: signed(4), zoom: Int(zoom[0]) | Int(zoom[1]) << 8)
    }
}

// One owner per physical device. Call synchronously from one serial control queue.
public protocol GimbalControl: AnyObject {
    var limits: Limits { get }
    var identity: String? { get }
    func read() throws -> Pose
    func move(to: Pose, panTilt: Bool, zoom: Bool) throws
}

public final class PocketCamera: GimbalControl {
    private let handle: OpaquePointer
    public let limits: Limits
    public let identity: String?
    private static let panTilt: UInt8 = 0x0d, zoom: UInt8 = 0x0b
    private static func transfer(_ h: OpaquePointer, _ control: UInt8, _ request: UInt8, _ payload: [UInt8]) throws -> [UInt8] {
        var data = payload
        let ok = data.withUnsafeMutableBytes { pocket_transfer(h, control, request, $0.baseAddress, UInt16($0.count)) }
        guard ok != 0 else {
            throw PocketError(String(format: "UVC request 0x%02x to control 0x%02x failed. Check the USB connection.", request, control))
        }
        return data
    }
    private static func query(_ h: OpaquePointer, _ request: UInt8) throws -> Pose {
        try UVC.decode(pt: transfer(h, panTilt, request, Array(repeating: 0, count: 8)),
                       zoom: transfer(h, zoom, request, [0,0]))
    }
    public init() throws {
        guard let h = pocket_open(0, 0) else { throw PocketError("Connect one Pocket 3 in Webcam mode to enable USB controls.") }
        do {
            for (control, bit) in [(Self.panTilt, 11), (Self.zoom, 9)] {
                guard pocket_controls(h) & (1 << bit) != 0,
                      try Self.transfer(h, control, 0x86, [0])[0] & 7 == 3 else {
                    throw PocketError("Camera does not advertise enabled read/write control \(control).")
                }
            }
            limits = try Limits(min: Self.query(h, 0x82), max: Self.query(h, 0x83),
                                step: Self.query(h, 0x84), home: Self.query(h, 0x87))
            let serial = String(cString: pocket_serial(h))
            identity = serial.isEmpty ? nil : Data(SHA256.hash(data: Data(serial.utf8))).base64EncodedString()
            handle = h
        } catch { pocket_close(h); throw error }
    }
    deinit { pocket_close(handle) }
    /// Observations can exceed SET_CUR bounds when the head is tilted by hand.
    /// Keep these values separate from restorable targets.
    public func feedback() throws -> Pose { try Self.query(handle, 0x81) }
    public func read() throws -> Pose {
        let p = try feedback()
        try limits.validate(p)
        return p
    }
    public func move(to target: Pose, panTilt: Bool = true, zoom: Bool = true) throws {
        // A zoom-only SET_CUR carries no pan or tilt bytes.
        var request = target
        if !panTilt { request.pan = limits.home.pan; request.tilt = limits.home.tilt }
        try limits.validate(request)
        if panTilt { _ = try Self.transfer(handle, Self.panTilt, 1, UVC.encodePT(target)) }
        if zoom { _ = try Self.transfer(handle, Self.zoom, 1, UVC.encodeZoom(target.zoom)) }
    }
}
