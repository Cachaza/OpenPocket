import Accelerate
import AVFoundation
import PocketKit

// The preferred input survives temporary fallback and is never overwritten by hot plug.
struct MicRouting {
    var preferred = ""
    var automatic = true
    private var ignored = Set<String>()

    static func receiver(_ name: String) -> Bool {
        let compact = name.lowercased().filter { $0.isLetter || $0.isNumber }
        // Only audio inputs explicitly named for the DJI Mic line. A transmitter
        // volume, a generic USB microphone and OsmoPocket3 are never candidates.
        return compact.hasPrefix("djimic") && !compact.contains("transmitter") && !compact.contains("tx")
    }

    mutating func select(_ id: String, receivers: [String]) {
        preferred = id
        ignored = Set(receivers)
    }

    mutating func resolve(available: [String], receivers: [String]) -> String {
        ignored.formIntersection(receivers)
        guard automatic, !preferred.isEmpty else { return preferred }
        let candidates = receivers.filter { !ignored.contains($0) }
        if candidates.count == 1, let receiver = candidates.first { return receiver }
        if !available.contains(preferred), available.contains(PocketAudio.route) { return PocketAudio.route }
        return preferred
    }
}

enum PocketMix: String {
    case waiting = "Listening…"
    case silent = "No signal · check camera mute"
    case dualMono = "Likely DJI Mic 2"
    case stereo = "Likely camera mics"
    case unknown = "Unknown mix"
}

struct MixProbe {
    private var pattern: Bool?
    private var count = 0
    private(set) var result: PocketMix = .waiting

    mutating func observe(_ levels: AudioLevels) {
        guard levels.hasSignal, let identical = levels.identicalChannels else {
            pattern = nil; count = 0
            result = levels.hasSignal ? .unknown : .silent
            return
        }
        if pattern != identical { count = 0; result = .waiting; pattern = identical }
        // Match the two-second observation used in Diagnostics/audio.swift.
        let window = Int(levels.rate * 2)
        count = min(window, count + levels.frames)
        if count == window { result = identical ? .dualMono : .stereo }
    }
}

struct MacMix: Equatable {
    var muted = false
    var level: Float = 1
    var scale: Float { muted ? 0 : level }

    // Work on a private PCM copy. Never edit AVFoundation's shared capture
    // buffers or change the device volume used by other Mac applications.
    func process(_ sample: CMSampleBuffer) throws -> CMSampleBuffer {
        if scale == 1 { return sample }
        guard let description = sample.formatDescription,
              let stream = description.audioStreamBasicDescription else { throw PocketError("Missing PCM format.") }
        var asbd = stream
        guard let format = AVAudioFormat(streamDescription: &asbd),
              format.commonFormat == .pcmFormatFloat32, format.isInterleaved,
              let frames = AVAudioFrameCount(exactly: sample.numSamples),
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let values = pcm.floatChannelData?.pointee else { throw PocketError("Expected interleaved Float32 microphone audio.") }
        pcm.frameLength = frames
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames), into: pcm.mutableAudioBufferList) == noErr
        else { throw PocketError("Cannot copy microphone audio.") }
        var factor = scale
        vDSP_vsmul(values, 1, &factor, values, 1, vDSP_Length(frames) * vDSP_Length(format.channelCount))
        var timing = CMSampleTimingInfo()
        var copy: CMSampleBuffer?
        guard CMSampleBufferGetSampleTimingInfo(sample, at: 0, timingInfoOut: &timing) == noErr,
              CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil,
                refcon: nil, formatDescription: description, sampleCount: sample.numSamples, sampleTimingEntryCount: 1,
                sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &copy) == noErr,
              let copy, CMSampleBufferSetDataBufferFromAudioBufferList(copy, blockBufferAllocator: nil,
                blockBufferMemoryAllocator: nil, flags: 0, bufferList: pcm.audioBufferList) == noErr,
              CMSampleBufferSetDataReady(copy) == noErr else { throw PocketError("Cannot prepare the adjusted microphone audio.") }
        return copy
    }
}
