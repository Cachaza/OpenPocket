import PocketKit
import AVFoundation
import XCTest
import CoreImage
@testable import OpenPocket

final class RecordingTests: XCTestCase {
    func testReadingsNeverInventExposureFromFrameRate() {
        let blank = CameraReadings(properties: [:])
        XCTAssertNil(blank.iso)
        XCTAssertNil(blank.shutter)
        XCTAssertNil(blank.aperture)
        XCTAssertNil(blank.whiteBalance)
        let sample = CameraReadings(properties: [kCGImagePropertyExifDictionary as String: [
            kCGImagePropertyExifExposureTime as String: 1.0/60,
            kCGImagePropertyExifISOSpeedRatings as String: [200],
            kCGImagePropertyExifWhiteBalance as String: 1,
            kCGImagePropertyExifFNumber as String: 2.0
        ]])
        XCTAssertEqual(sample.shutter, 1.0/60)
        XCTAssertEqual(sample.iso, 200)
        XCTAssertEqual(sample.aperture, 2)
        XCTAssertEqual(sample.whiteBalance, "Manual")
    }

    func testInspectionCropRespectsEdgesAndFlippedY() {
        let source = CGRect(x: 0, y: 0, width: 3840, height: 2160)
        let display = CGSize(width: 960, height: 540)
        XCTAssertEqual(ControlInput.inspectionCrop(source: source, drawable: display, point: .zero),
                       CGRect(x: 0, y: 1620, width: 960, height: 540))
        XCTAssertEqual(ControlInput.inspectionCrop(source: source, drawable: display, point: CGPoint(x: 1, y: 1)),
                       CGRect(x: 2880, y: 0, width: 960, height: 540))
        XCTAssertEqual(ControlInput.inspectionCrop(source: source, drawable: source.size, point: CGPoint(x: 0.5, y: 0.5)),
                       CGRect(x: 960, y: 540, width: 1920, height: 1080))
    }

    func testPauseClockWaitsForVideoAndKeepsAudioInStep() {
        var clock = TakeClock()
        func time(_ i: Int64) -> CMTime { CMTime(value: i, timescale: 30) }
        XCTAssertEqual(clock.videoTime(time(0), frameDuration: time(1)), .zero)
        XCTAssertEqual(clock.audioTime(time(0), duration: time(2)), .zero)
        clock.setPaused(true)
        XCTAssertNil(clock.videoTime(time(1), frameDuration: time(1)))
        XCTAssertNil(clock.audioTime(time(1), duration: time(1)))
        clock.setPaused(false)
        XCTAssertNil(clock.audioTime(time(30), duration: time(1)))
        XCTAssertEqual(clock.videoTime(time(31), frameDuration: time(1)), time(2))
        XCTAssertNil(clock.audioTime(time(30), duration: time(1)))
        XCTAssertEqual(clock.audioTime(time(32), duration: time(1)), time(3))
        clock.setPaused(true)
        clock.setPaused(false)
        XCTAssertEqual(clock.videoTime(time(62), frameDuration: time(1)), time(4))
    }

    @MainActor func testMissingInputBlocksSilentDowngrade() {
        let studio = Studio()
        studio.live = true
        studio.micID = PocketAudio.route
        XCTAssertFalse(studio.enabledForRecording)
        studio.record()
        XCTAssertFalse(studio.busy)
        studio.micID = ""
        XCTAssertTrue(studio.enabledForRecording)
    }

    // One 30 fps video frame of 48 kHz stereo. Distinct test tones and levels
    // detect lost, swapped or collapsed channels. No microphone or camera needed.
    private func tone(at time: CMTime, silent: Bool = false, mono: Bool = false) throws -> CMSampleBuffer {
        let rate = 48000
        let count = rate / 30
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(rate), channels: 2, interleaved: true))
        let audio = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
        audio.frameLength = AVAudioFrameCount(count)
        let data = try XCTUnwrap(audio.floatChannelData).pointee
        for i in 0..<count {
            let phase = Double(i) * 2 * Double.pi / Double(rate)
            data[i*2] = silent ? 0 : Float(sin(600 * phase) / 2)
            data[i*2+1] = mono ? data[i*2] : silent ? 0 : Float(sin(1200 * phase) / 8)
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: Int32(rate)), presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription,
            sampleCount: count, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample), noErr)
        let result = try XCTUnwrap(sample)
        XCTAssertEqual(CMSampleBufferSetDataBufferFromAudioBufferList(result, blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: audio.audioBufferList), noErr)
        XCTAssertEqual(CMSampleBufferSetDataReady(result), noErr)
        return result
    }

    func testMacMixOwnsAdjustedSamplesAndKeepsTiming() throws {
        let input = try tone(at: CMTime(value: 1, timescale: 30))
        let half = try MacMix(level: 0.5).process(input)
        let silent = try MacMix(muted: true).process(input)
        XCTAssertEqual(half.presentationTimeStamp, input.presentationTimeStamp)
        XCTAssertEqual(silent.duration, input.duration)
        XCTAssertEqual(AudioLevels(half)?.peaks, [0.25, 0.0625])
        XCTAssertEqual(AudioLevels(silent)?.peaks, [0, 0])
        XCTAssertEqual(AudioLevels(input)?.peaks, [0.5, 0.125])
    }

    func testSourceEstimateNeedsSoundAndResetsBetweenPatterns() throws {
        let mono = try XCTUnwrap(AudioLevels(tone(at: .zero, mono: true)))
        let stereo = try XCTUnwrap(AudioLevels(tone(at: .zero)))
        let quiet = try XCTUnwrap(AudioLevels(tone(at: .zero, silent: true)))
        var probe = MixProbe()
        let window = Int(mono.rate) * 2 / mono.frames
        for _ in 1..<window { probe.observe(mono) }
        XCTAssertEqual(probe.result, .waiting)
        probe.observe(mono)
        XCTAssertEqual(probe.result, .dualMono)
        probe.observe(quiet)
        XCTAssertEqual(probe.result, .silent)
        for _ in 0..<window { probe.observe(stereo) }
        XCTAssertEqual(probe.result, .stereo)
        probe.observe(mono)
        XCTAssertEqual(probe.result, .waiting)
    }

    func testMicSwitchAndRestore() {
        let pocket = PocketAudio.route
        var route = MicRouting()
        XCTAssertTrue(MicRouting.receiver("DJI Mic 2 RX"))
        XCTAssertFalse(MicRouting.receiver("USB Microphone"))
        XCTAssertFalse(MicRouting.receiver("DJI Mic 2 TX"))
        XCTAssertFalse(MicRouting.receiver("OsmoPocket3"))
        XCTAssertEqual(route.resolve(available: [pocket,"rx"], receivers: ["rx"]), "")
        route.select("desk", receivers: [])
        XCTAssertEqual(route.resolve(available: [pocket,"desk","rx"], receivers: ["rx"]), "rx")
        XCTAssertEqual(route.resolve(available: [pocket,"desk"], receivers: []), "desk")
        XCTAssertEqual(route.resolve(available: [pocket], receivers: []), pocket)
        XCTAssertEqual(route.resolve(available: [pocket,"desk"], receivers: []), "desk")
        route.select(pocket, receivers: ["rx"])
        XCTAssertEqual(route.resolve(available: [pocket,"rx"], receivers: ["rx"]), pocket)
        XCTAssertEqual(route.resolve(available: [pocket], receivers: []), pocket)
        XCTAssertEqual(route.resolve(available: [pocket,"rx"], receivers: ["rx"]), "rx")
        route.automatic = false
        XCTAssertEqual(route.resolve(available: ["rx"], receivers: ["rx"]), pocket)
    }

    @MainActor func testMacMixViaMCP() throws {
        let studio = Studio()
        let state = try studio.performCommand("microphone", ["muted":true, "level":0.5])
        XCTAssertEqual(state["macMuted"] as? Bool, true)
        XCTAssertEqual(studio.mix.level, 0.5)
        XCTAssertThrowsError(try studio.performCommand("microphone", ["muted":false,"level":2]))
        XCTAssertTrue(studio.mix.muted)
        studio.busy = true
        XCTAssertThrowsError(try studio.performCommand("microphone", ["input":"Video only"]))
        _ = try studio.performCommand("microphone", ["muted":false])
        XCTAssertFalse(studio.mix.muted)
    }

    func testChannelPeaksAndDigitalSilence() throws {
        let quiet = try XCTUnwrap(AudioLevels(tone(at: .zero, silent: true)))
        XCTAssertFalse(quiet.hasSignal)
        let live = try XCTUnwrap(AudioLevels(tone(at: .zero)))
        XCTAssertTrue(live.hasSignal)
        XCTAssertEqual(live.peaks, [0.5, 0.125])
    }

    func testStereoMovieRoundTripWithPause() async throws {
        let file = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: file) }
        let size = Resolution.small.size
        let frame = CMTime(value: 1, timescale: 30)
        let movie = try Movie(url: file, dimensions: CMVideoDimensions(width: size.0, height: size.1),
            audioSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48000],
            bake: false, frameDuration: frame)
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, Int(size.0), Int(size.1), kCVPixelFormatType_32BGRA, nil, &buffer), kCVReturnSuccess)
        let pixels = try XCTUnwrap(buffer)
        var description: CMVideoFormatDescription?
        XCTAssertEqual(CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &description), noErr)
        let context = CIContext()
        // Single frame on each side of a one-second pause. Each frame has
        // more samples than one AAC-LC packet (1024 samples).
        for index in [0, 1, 31] {
            movie.setPaused(index == 1)
            let pts = CMTime(value: Int64(index), timescale: 30)
            var timing = CMSampleTimingInfo(duration: frame, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
            var video: CMSampleBuffer?
            XCTAssertEqual(CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixels,
                formatDescription: try XCTUnwrap(description), sampleTiming: &timing, sampleBufferOut: &video), noErr)
            try movie.appendVideo(XCTUnwrap(video), processed: CIImage(cvPixelBuffer: pixels), context: context)
            let pcm = try tone(at: pts)
            try movie.appendAudio(pcm, levels: XCTUnwrap(AudioLevels(pcm)))
        }
        let summary: String = await withCheckedContinuation { continuation in
            movie.finish(drops: 0, reason: nil) { _, summary in continuation.resume(returning: summary) }
        }
        XCTAssertFalse(summary.contains("Silent"), summary)
        XCTAssertEqual(movie.frames, 2)
        XCTAssertEqual(movie.audioSamples, 2)
        let asset = AVURLAsset(url: file)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(tracks.first)
        let duration = try await track.load(.timeRange).duration
        XCTAssertLessThan(duration.seconds, 1)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: AudioLevels.pcm)
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var peak: [Float] = [0, 0]
        while let sample = output.copyNextSampleBuffer() {
            let levels = try XCTUnwrap(AudioLevels(sample))
            peak = zip(peak, levels.peaks).map(max)
        }
        XCTAssertEqual(reader.status, .completed)
        XCTAssertEqual(peak.count, 2)
        XCTAssertGreaterThan(peak[0], peak[1])
        XCTAssertGreaterThan(peak[1], 0)
        print("Decoded test-tone peaks", peak)
    }
}

extension RecordingTests {
    func testAtlasAndHistogramGeometry() throws {
        // Smallest 3D cube supported by Core Image, laid out as two tiles.
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = Data([0,0,0,255, 255,0,0,255, 0,0,255,255, 255,0,255,255,
                          0,255,0,255, 255,255,0,255, 0,255,255,255, 255,255,255,255])
        let cg = try XCTUnwrap(CGImage(width: 4, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 16,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: XCTUnwrap(CGDataProvider(data: bytes as CFData)), decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let cube = try Cube(png: url, supported: 2...128)
        XCTAssertEqual(cube.dimension, 2)
        let identity = try Cube(text: "LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1", supported: 2...128)
        XCTAssertEqual(cube.rgba, identity.rgba)
        XCTAssertThrowsError(try Cube(png: url, supported: 3...128))
        let input = CIImage(cgImage: cg)
        let histogram = ImagePipeline.histogram(input)
        XCTAssertEqual(histogram.extent.width, CGFloat(Int(UInt8.max) + 1))
        XCTAssertNotNil(CIContext().createCGImage(histogram, from: histogram.extent))
    }

    func testSoftwareLookResetsWithoutChangingRecordingOrOrientation() {
        var look = Look()
        look.gestures = true; look.bake = true; look.turns = 3; look.mirror = true
        look.exposure = 1; look.style = .fade; look.intensity = 0.5
        look.temperature = 2000; look.highlights = 0.5; look.vibrance = 1; look.shadows = 1
        let image = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        XCTAssertEqual(look.apply(image, warp: nil).extent, image.extent)
        look.resetAdjustments()
        XCTAssertTrue(look.bake && look.gestures && look.mirror)
        XCTAssertEqual(look.turns, 3)
        XCTAssertEqual(look.temperature, Look.neutral)
        XCTAssertEqual(look.exposure, 0)
        XCTAssertEqual(look.style, .fade)
        XCTAssertEqual(look.intensity, 1)
    }
}
