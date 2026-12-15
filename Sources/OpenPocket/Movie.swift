import AVFoundation
import CoreImage
import PocketKit

enum MovieCodec: String, CaseIterable {
    case hevc = "HEVC", h264 = "H.264", proRes = "ProRes 422"
    var type: AVVideoCodecType {
        switch self { case .hevc: .hevc; case .h264: .h264; case .proRes: .proRes422 }
    }
}

/// Called only on the sample queue. A file starts at the first accepted video PTS.
final class Movie {
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput?
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var clock = TakeClock()
    private let frameDuration: CMTime
    var paused: Bool { clock.paused }
    func setPaused(_ value: Bool) { clock.setPaused(value) }
    private var start: CMTime?
    private var last: CMTime?
    private(set) var frames = 0
    private(set) var audioSamples = 0
    private var heardSignal = false
    private(set) var missed = 0
    private(set) var largestGap: Double = 0
    var duration: Double { guard let last, let start else { return 0 }; return (last - start).seconds }
    var url: URL { writer.outputURL }

    init(url: URL, dimensions: CMVideoDimensions, audioSettings: [String: Any]?, bake: Bool, frameDuration: CMTime, codec: MovieCodec = .hevc) throws {
        self.frameDuration = frameDuration
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // Apple recommends at least 10 s for QuickTime fragments on external
        // storage. Periodic flushes also make disk growth observable.
        writer.movieFragmentInterval = CMTime(value: 10, timescale: 1)
        var settings: [String: Any] = [AVVideoCodecKey: codec.type,
             AVVideoWidthKey: Int(dimensions.width), AVVideoHeightKey: Int(dimensions.height)]
        if bake {
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        }
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw PocketError("This Mac cannot encode \(codec.rawValue) at \(dimensions.width) × \(dimensions.height). Select another codec or frame size.")
        }
        video = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        video.expectsMediaDataInRealTime = true
        if bake {
            adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(dimensions.width),
                kCVPixelBufferHeightKey as String: Int(dimensions.height),
                kCVPixelBufferMetalCompatibilityKey as String: true])
        } else { adaptor = nil }
        guard writer.canAdd(video) else { throw PocketError("\(codec.rawValue) unavailable for \(dimensions.width) × \(dimensions.height). Choose another codec or resolution.") }
        writer.add(video)
        if let audioSettings {
            let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            sound.expectsMediaDataInRealTime = true
            guard writer.canAdd(sound) else { throw PocketError("Cannot encode this microphone. Choose another input.") }
            writer.add(sound)
            audio = sound
        } else { audio = nil }
        guard writer.startWriting() else { throw writer.error ?? PocketError("Could not start recording.") }
    }

    func appendVideo(_ sample: CMSampleBuffer, processed: CIImage, context: CIContext) throws {
        guard let pts = clock.videoTime(sample.presentationTimeStamp, frameDuration: frameDuration) else { return }
        if start == nil { writer.startSession(atSourceTime: pts); start = pts }
        if let last, pts <= last { missed += 1; return }
        guard writer.status == .writing else { throw writer.error ?? PocketError("Recording interrupted.") }
        guard video.isReadyForMoreMediaData else { missed += 1; return }
        let ok: Bool
        if let adaptor {
            var out: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess,
                  let out else { throw PocketError("No recording buffer. Close other video apps or choose HD.") }
            context.render(processed, to: out, bounds: processed.extent, colorSpace: CGColorSpace(name: CGColorSpace.itur_709))
            ok = adaptor.append(out, withPresentationTime: pts)
        } else { ok = video.append(try TakeClock.retime(sample, to: pts)) }
        guard ok else { throw writer.error ?? PocketError("Could not append video.") }
        if let last { largestGap = max(largestGap, (pts - last).seconds) }
        last = pts
        frames += 1
    }
    func appendAudio(_ sample: CMSampleBuffer, levels: AudioLevels) throws {
        guard let audio, let start, let pts = clock.audioTime(sample.presentationTimeStamp, duration: sample.duration),
              pts >= start else { return }
        guard audio.isReadyForMoreMediaData, audio.append(try TakeClock.retime(sample, to: pts)) else {
            throw writer.error ?? PocketError("Audio encoder overrun. Check the recording and microphone.")
        }
        audioSamples += 1
        if levels.hasSignal { heardSignal = true }
    }
    func finish(drops: Int, reason: String?, completion: @escaping (URL?, String) -> Void) {
        guard frames > 0 else {
            writer.cancelWriting()
            completion(nil, reason ?? "No video received. Recording cancelled.")
            return
        }
        video.markAsFinished()
        audio?.markAsFinished()
        writer.finishWriting { [self] in
            guard writer.status == .completed else {
                completion(nil, writer.error?.localizedDescription ?? "Recording could not be finalized.")
                return
            }
            let missing = audio == nil || heardSignal ? "" : audioSamples == 0
                ? "No audio captured. Check the input. " : "Silent audio track. Check the microphone and camera mute. "
            let summary = String(format: "%d frames · %d dropped · longest gap %.0f ms", frames, drops + missed, largestGap * 1000)
            completion(url, [reason, missing + summary].compactMap { $0 }.joined(separator: " "))
        }
    }
}
