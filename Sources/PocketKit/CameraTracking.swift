import CoreGraphics
import Foundation

/// Camera-reported normalized coordinates. These are independent of any
/// local image processing. See docs/camera-tracking.md for wire references.
public enum CameraTracking: Equatable, Sendable {
    case idle
    case locked(CGRect?)

    public init?(push: ArraySlice<UInt8>) {
        guard push.count == 23, push.prefix(5).allSatisfy({ $0 == 0 }),
              let box = Self.rectangle(push.dropFirst(7)) else { return nil }
        self = .locked(box)
    }

    public init?(reply: ArraySlice<UInt8>) {
        guard reply.count == 4 || reply.count == 20 else { return nil }
        // Wi-Fi replies echo the last A6 selection ID even after clearing.
        // Match it in the requesting session before accepting that state.
        guard reply.first == 0 else { return nil }
        switch reply[reply.startIndex+1] {
        case 0: self = .idle
        // The meaning of trailing data on a poll is unconfirmed. Only draw live pushes.
        case 1: self = .locked(nil)
        default: return nil
        }
    }

    private static func rectangle(_ bytes: ArraySlice<UInt8>) -> CGRect? {
        guard bytes.count == 4 * MemoryLayout<Float>.size else { return nil }
        let fields = stride(from: bytes.startIndex, to: bytes.endIndex, by: 4).map { offset in
            let bits = bytes[offset..<(offset+4)].reversed().reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            return CGFloat(Float(bitPattern: bits))
        }
        guard fields.allSatisfy({ $0.isFinite && (0...1).contains($0) }),
              fields[2] > 0, fields[3] > 0 else { return nil }
        return CGRect(x: fields[0]-fields[2]/2, y: fields[1]-fields[3]/2,
                      width: fields[2], height: fields[3]).intersection(CGRect(x: 0,y: 0,width: 1,height: 1))
    }
}
