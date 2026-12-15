import Foundation
import CoreMedia
import VideoToolbox

// Pocket 3 type-2 packets. The transport group can change inside a picture.
// Osmo Client §§5.8, 12. Discard incomplete pictures on gaps or a new header.
struct PictureAssembler {
    private var bytes = [UInt8]()
    private var remaining = 0
    private var next: UInt16?

    mutating func receive(_ body: [UInt8], sequence: UInt16) -> [UInt8]? {
        let data = body.dropFirst(12)
        if data.starts(with: [0,0,1,255]) {
            bytes = []; remaining = 0
            guard data.count >= 16, body[20] == 0x90 else { return nil }
            remaining = body[16..<20].reversed().reduce(0) { ($0 << 8) | Int($1) }
        } else if sequence != next {
            bytes = []; remaining = 0
            return nil
        }
        next = sequence &+ 8
        let part = data.starts(with: [0,0,1,255]) ? data.dropFirst(16) : data
        guard remaining > 0, part.count <= remaining else { bytes = []; remaining = 0; return nil }
        bytes += part
        remaining -= part.count
        guard remaining == 0 else { return nil }
        defer { bytes = [] }
        return bytes
    }
}

struct AVCFrame {
    var sps: [UInt8]?
    var pps: [UInt8]?
    var samples = Data()

    // Annex B start codes → big-endian AVC lengths. The Pocket sends SPS/PPS
    // separately. Only feed slice NALs to the decoder, excluding vendor SEI.
    init(_ bytes: [UInt8]) {
        var start: Int?
        func consume(_ end: Int) {
            guard let start, start < end else { return }
            let nal = bytes[start..<end]
            switch bytes[start] & 31 {
            case 7: sps = Array(nal)
            case 8: pps = Array(nal)
            case 1, 5:
                var length = UInt32(nal.count).bigEndian
                withUnsafeBytes(of: &length) { samples.append(contentsOf: $0) }
                samples.append(contentsOf: nal)
            default: break
            }
        }
        var zeros = 0
        for (i,b) in bytes.enumerated() {
            if b == 1, zeros >= 2 { consume(i - zeros); start = i+1 }
            zeros = b == 0 ? zeros+1 : 0
        }
        consume(bytes.count)
    }
}

/// Decodes only the low-resolution wireless monitor. A session belongs to
/// one connection. Decoded frames are never passed to the Mac movie writer.
final class WirelessDecoder {
    private let queue = DispatchQueue(label: "org.openpocket.preview")
    private var sps: [UInt8]?, pps: [UInt8]?
    private var format: CMVideoFormatDescription?
    private var session: VTDecompressionSession?
    private let deliver: (Result<CVPixelBuffer,Error>) -> Void

    init(deliver: @escaping (Result<CVPixelBuffer,Error>) -> Void) { self.deliver = deliver }
    deinit { if let session { VTDecompressionSessionInvalidate(session) } }

    func submit(_ picture: [UInt8]) {
        queue.async { [weak self] in
            guard let self else { return }
            do { try self.decode(AVCFrame(picture)) }
            catch { self.output(.failure(error)) }
        }
    }

    private func output(_ result: Result<CVPixelBuffer,Error>) {
        DispatchQueue.main.async { [weak self] in self?.deliver(result) }
    }

    private func check(_ code: OSStatus) throws {
        if code != noErr { throw PocketError("Wireless H.264 decoder error \(code). Reconnect the preview if it persists.") }
    }

    private func decode(_ picture: AVCFrame) throws {
        if let value = picture.sps, sps != value { sps = value; format = nil }
        if let value = picture.pps, pps != value { pps = value; format = nil }
        guard let sps, let pps, !picture.samples.isEmpty else { return }
        if format == nil {
            if let session { VTDecompressionSessionInvalidate(session); self.session = nil }
            try sps.withUnsafeBufferPointer { a in
                try pps.withUnsafeBufferPointer { b in
                    try check(CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: 2,
                        parameterSetPointers: [a.baseAddress!,b.baseAddress!], parameterSetSizes: [a.count,b.count],
                        nalUnitHeaderLength: 4, formatDescriptionOut: &format))
                }
            }
        }
        guard let format else { return }
        if session == nil {
            try check(VTDecompressionSessionCreate(allocator: nil, formatDescription: format,
                decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &session))
        }
        guard let session else { return }
        let count = picture.samples.count
        var block: CMBlockBuffer?
        try check(CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: count,
            blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: count, flags: 0, blockBufferOut: &block))
        guard let block else { return }
        try picture.samples.withUnsafeBytes {
            try check(CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: count))
        }
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        try check(CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: [count], sampleBufferOut: &sample))
        guard let sample else { return }
        try check(VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) {
            [weak self] status, _, image, _, _ in
            if let image, status == noErr { self?.output(.success(image)) }
            else if status != noErr { self?.output(.failure(PocketError("Waiting for a complete Pocket picture (\(status))."))) }
        })
    }
}
