import AVFoundation
import PocketKit

/// The first video after a pause establishes one common time shift for both
/// tracks. Keep the end of the last audio packet if it outran the video.
struct TakeClock {
    private(set) var paused = false
    private var resumePending = false
    private var next = CMTime.invalid
    private var offset = CMTime.zero
    private var segmentStart = CMTime.invalid

    mutating func setPaused(_ value: Bool) {
        guard paused != value else { return }
        paused = value
        resumePending = !value
    }

    mutating func videoTime(_ source: CMTime, frameDuration: CMTime) -> CMTime? {
        guard !paused else { return nil }
        if resumePending {
            if next.isValid { offset = max(offset, source - next) }
            resumePending = false
            segmentStart = source
        }
        let time = source - offset
        next = next.isValid ? max(next, time + frameDuration) : time + frameDuration
        return time
    }

    mutating func audioTime(_ source: CMTime, duration: CMTime) -> CMTime? {
        guard !paused, !resumePending, !segmentStart.isValid || source >= segmentStart else { return nil }
        let time = source - offset
        if duration.isValid { next = next.isValid ? max(next, time + duration) : time + duration }
        return time
    }

    // The capture outputs supply uncompressed video and PCM with a common
    // sample duration per buffer. Retain the timing of individual PCM samples.
    static func retime(_ sample: CMSampleBuffer, to pts: CMTime) throws -> CMSampleBuffer {
        guard sample.presentationTimeStamp != pts else { return sample }
        var timing = CMSampleTimingInfo()
        guard CMSampleBufferGetSampleTimingInfo(sample, at: 0, timingInfoOut: &timing) == noErr else {
            throw PocketError("Missing sample timing. Check the last take before resuming.")
        }
        timing.presentationTimeStamp = pts
        if timing.decodeTimeStamp.isValid { timing.decodeTimeStamp = timing.decodeTimeStamp - (sample.presentationTimeStamp - pts) }
        var result: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sample,
            sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &result)
        guard status == noErr, let result else { throw PocketError("Could not resume track timing (\(status)). Review the take.") }
        return result
    }
}
