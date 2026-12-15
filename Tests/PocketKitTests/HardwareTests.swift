import XCTest
import AVFoundation
import PocketKit
@testable import OpenPocket

final class HardwareTests: XCTestCase {
    // Opt-in only. Discard local files, leave all other cameras and microphones alone.
    func testPocketSession() async throws { try await capture(controls: true) }

    func testPocketMedia() async throws { try await capture(controls: false) }

    private func capture(controls: Bool) async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["OPENPOCKET_HARDWARE"] == "1" else { throw XCTSkip("Set OPENPOCKET_HARDWARE=1 with Pocket 3 connected.") }
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified).devices
            .filter { $0.modelID == "UVC Camera VendorID_11427 ProductID_35" && $0.localizedName.contains("Pocket3") }
        XCTAssertEqual(devices.count, 1)
        let camera = try XCTUnwrap(devices.first)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let movie = folder.appendingPathComponent("trial.mov")
        let storage = folder.appendingPathComponent("shot.json")
        let live = expectation(description: "First UHD frame")
        let started = expectation(description: "Writer started")
        let saved = expectation(description: "Writer finished")
        let media = Media()
        let bake = env["OPENPOCKET_BAKE"] == "1"
        let codec: MovieCodec = env["OPENPOCKET_PRORES"] == "1" ? .proRes : env["OPENPOCKET_H264"] == "1" ? .h264 : .hevc
        let pause = !controls && env["OPENPOCKET_PAUSE"] == "1"
        var look = Look()
        look.bake = bake
        look.turns = 1; look.mirror = true
        if bake {
            XCTAssertNotNil(media.pipeline.warp)
            look.exposure = 1
            look.temperature = 5000
            look.style = .mono
            look.intensity = 0.5
            look.highlights = 0.8
            look.shadows = 0.5
            look.vibrance = 0.5
            look.radial = 0.1
        }
        media.setLook(look)
        let growthTest = env["OPENPOCKET_GROWTH"] == "1" && !controls && !pause
        var disk = DiskEstimate()
        var lastSize = 0
        let mixTest = env["OPENPOCKET_MIX"] == "1" && !controls && !pause && !growthTest
        if mixTest {
            // Half-amplitude followed by a full second muted, then unity.
            media.audioMix(MacMix(level: 0.5), listen: false)
        }
        var probe = MixProbe()
        var measured = false
        media.event = { event in
            switch event {
            case .progress(let duration, _, let url) where growthTest:
                if let sample = DiskEstimate.measure(url) {
                    let seconds = disk.observe(free: sample.free, bytes: sample.bytes, duration: duration)
                    if lastSize != sample.bytes {
                        print("Growth",duration,sample.bytes,seconds != nil)
                        lastSize = sample.bytes
                    }
                }
            case .meter(let levels):
                probe.observe(levels)
                guard !measured else { break }
                measured = true
                XCTAssertEqual(levels.peaks.count, 2)
                XCTAssertEqual(levels.rate, 48000)
                print("Levels", levels.rate, levels.peaks.count, "channels")
            case .issue(let reason): XCTFail(reason)
            case .live(let size): XCTAssertEqual(size, "3840 × 2160"); live.fulfill()
            case .recording: started.fulfill()
            case .finished(let result,let summary):
                print("Writer:", summary)
                if mixTest { print("Pocket source estimate", probe.result.rawValue) }
                XCTAssertEqual(result, movie)
                saved.fulfill()
            default: break
            }
        }
        var mic: AVCaptureDevice?
        if env["OPENPOCKET_AUDIO"] == "1" || mixTest {
            let inputs = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone,.external], mediaType: .audio, position: .unspecified).devices
            mic = try XCTUnwrap(inputs.first { $0.modelID == "OsmoPocket3:2CA3:0023" })
        }
        media.connect(camera: camera, resolution: .uhd, fps: 30, mic: mic, listen: false)
        defer { media.connect(camera: nil, resolution: .uhd, fps: 30, mic: nil, listen: false) }
        // Match the observation window from the independent diagnostic.
        await fulfillment(of: [live], timeout: 20)
        if let properties = media.pipeline.frame()?.properties {
            print("Metadata keys", properties.keys.sorted())
        }
        let jpeg = try media.pipeline.thumbnail(width: 192)
        XCTAssertFalse(jpeg.isEmpty)
        if controls {
            let original: Pose
            do {
                let device = try PocketCamera()
                let serial = try XCTUnwrap(device.identity)
                original = try device.read()
                var book = ShotBook(identity: serial, limits: device.limits)
                book.last = original; book.automatic = true
                book.shots = [Shot(name: "Trial", pose: original, thumbnail: jpeg)]
                try book.save(at: storage)
            }
            let device = try PocketCamera()
            let read = try ShotBook.load(at: storage, identity: device.identity, limits: device.limits)
            let restore = try XCTUnwrap(read.automaticTarget(for: device.identity, ranges: device.limits))
            XCTAssertEqual(restore, original)
            XCTAssertEqual(read.shots.first?.thumbnail, jpeg)
            media.begin(movie, codec: codec)
            await fulfillment(of: [started], timeout: 20)
            if env["OPENPOCKET_MOVE"] == "1" {
                let target = device.limits.nudged(restore, horizontal: restore.pan > 0 ? -1 : 1, vertical: restore.tilt > 0 ? -1 : 1)
                do {
                    try device.move(to: target, zoom: false)
                    try await Task.sleep(for: .seconds(1))
                    let now = try device.read()
                    print("Target", target, "observed", now)
                    XCTAssertTrue(device.limits.near(target, now))
                } catch {
                    try device.move(to: restore, zoom: false)
                    throw error
                }
                try device.move(to: restore, zoom: false)
            } else { try await Task.sleep(for: .seconds(1)) }
            try await Task.sleep(for: .seconds(1))
            let returned = try device.read()
            print("Saved", restore, "observed", returned)
            XCTAssertTrue(device.limits.near(restore, returned))
        } else {
            // Same recording interval as the two control phases, independent
            // of whether the current camera pose is in its writable range.
            media.begin(movie, codec: codec)
            await fulfillment(of: [started], timeout: 20)
            try await Task.sleep(for: .seconds(1))
            if mixTest {
                media.audioMix(MacMix(muted: true), listen: false)
                try await Task.sleep(for: .seconds(1))
                media.audioMix(MacMix(), listen: false)
            }
            if growthTest {
                // Reach two ten-second QuickTime fragment boundaries.
                try await Task.sleep(for: .seconds(20))
            }
            if pause {
                media.setPaused(true)
                try await Task.sleep(for: .seconds(1))
                media.setPaused(false)
            }
            try await Task.sleep(for: .seconds(1))
        }
        media.stop()
        await fulfillment(of: [saved], timeout: 20)
        if growthTest { XCTAssertTrue(disk.hasEstimate, "No growth beyond the initial writer header.") }
        let asset = AVURLAsset(url: movie)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 3840, height: 2160))
        print("Bytes", try movie.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        let formats = try await track.load(.formatDescriptions)
        let actual = try XCTUnwrap(formats.first)
        XCTAssertEqual(actual.mediaSubType.rawValue, codec == .hevc ? kCMVideoCodecType_HEVC : codec == .proRes ? kCMVideoCodecType_AppleProRes422 : kCMVideoCodecType_H264)
        let videoDuration = try await track.load(.timeRange).duration.seconds
        print("Video", codec.rawValue, videoDuration, "pause", pause)
        if pause {
            // The one-second pause must not remain in the two active seconds.
            XCTAssertGreaterThan(videoDuration, 1)
            XCTAssertLessThan(videoDuration, 3)
        }
        if mic != nil {
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            let audio = try XCTUnwrap(audioTracks.first)
            let time = try await audio.load(.timeRange)
            XCTAssertGreaterThan(time.duration.seconds, 0)
            XCTAssertTrue(measured)
            let videoTime = try await track.load(.timeRange)
            let overlap = CMTimeRangeGetIntersection(time, otherRange: videoTime)
            XCTAssertGreaterThan(overlap.duration.seconds, 0)
            let sound = try AVAssetReader(asset: asset)
            let pcm = AVAssetReaderTrackOutput(track: audio, outputSettings: AudioLevels.pcm)
            sound.add(pcm)
            XCTAssertTrue(sound.startReading())
            var peaks: [Float] = [0, 0]
            var samples = 0
            var silenceBetweenSignal = false, heardAfter = false
            while let buffer = pcm.copyNextSampleBuffer() {
                let levels = try XCTUnwrap(AudioLevels(buffer))
                XCTAssertEqual(levels.rate, 48000)
                XCTAssertEqual(levels.peaks.count, peaks.count)
                if mixTest {
                    if !levels.hasSignal && peaks.contains(where: { $0 > 0 }) { silenceBetweenSignal = true }
                    if silenceBetweenSignal && levels.hasSignal { heardAfter = true }
                }
                peaks = zip(peaks, levels.peaks).map(max)
                samples += buffer.numSamples
            }
            XCTAssertEqual(sound.status, .completed)
            if mixTest { XCTAssertTrue(heardAfter, "Expected signal, a silent interval and restored audio.") }
            XCTAssertGreaterThan(samples, 0)
            XCTAssertTrue(peaks.contains { $0 > 0 }, "Decoded digital silence. Check the transmitter and Pocket audio settings.")
            print("Audio duration", time.duration.seconds, "video", videoTime.duration.seconds,
                  "overlap", overlap.duration.seconds, "samples/channel", samples, "peaks", peaks)
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var decoded = 0
        while output.copyNextSampleBuffer() != nil { decoded += 1 }
        XCTAssertEqual(reader.status, .completed)
        XCTAssertGreaterThan(decoded, 0)
        print("Decoded", decoded, "UHD frames, applied look:", bake)
    }
}

extension HardwareTests {
    @MainActor
    func testAutomaticRecallWithNewControlSession() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["OPENPOCKET_HARDWARE"] == "1", env["OPENPOCKET_AUTORESTORE"] == "1" else {
            throw XCTSkip("Set OPENPOCKET_HARDWARE=1 OPENPOCKET_AUTORESTORE=1 with the gimbal clear.")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let rig = Rig(storage: folder)
        defer { rig.close(); try? FileManager.default.removeItem(at: folder) }
        let camera = try PocketCamera()
        let serial = try XCTUnwrap(camera.identity)
        let saved = try camera.read()
        let url = folder.appending(path: serial.replacingOccurrences(of: "/", with: "_") + ".json")
        var book = ShotBook(identity: serial, limits: camera.limits)
        book.automatic = true
        book.last = saved
        try book.save(at: url)
        let offset = camera.limits.nudged(saved, horizontal: saved.pan > 0 ? -1 : 1, vertical: 0)
        var verified = false
        defer { if !verified { try? camera.move(to: saved, zoom: false) } }
        try camera.move(to: offset, zoom: false)
        try await Task.sleep(for: .seconds(1))
        let moved = try camera.read()
        XCTAssertTrue(camera.limits.near(offset, moved))
        XCTAssertFalse(camera.limits.near(saved, moved))
        rig.open()
        // Observe an entire return phase, as in the standalone UVC trial.
        try await Task.sleep(for: .seconds(1))
        let restored = try camera.read()
        print("Automatic restore saved", saved, "offset", moved, "returned", restored)
        XCTAssertNotNil(rig.book)
        XCTAssertNil(rig.target)
        XCTAssertTrue(camera.limits.near(saved, restored), rig.note)
        verified = camera.limits.near(saved, restored)
    }
}

extension HardwareTests {
    @MainActor func testSingleStepKeyframesAndReturn() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["OPENPOCKET_HARDWARE"] == "1", env["OPENPOCKET_KEYFRAMES"] == "1" else {
            throw XCTSkip("Set OPENPOCKET_HARDWARE=1 OPENPOCKET_KEYFRAMES=1 with the gimbal clear.")
        }
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let rig = Rig(storage: root)
        let camera = try PocketCamera()
        let original = try camera.read()
        let limits = camera.limits
        XCTAssertEqual(limits.step.pan, Pose.unitsPerDegree)
        guard limits.step.pan == Pose.unitsPerDegree else { return }
        var returned = false
        defer {
            rig.close()
            if !returned { try? camera.move(to: original, zoom: false) }
            try? FileManager.default.removeItem(at: root)
        }
        rig.open()
        // The existing one-second observation window also forms each keyframe
        // leg. Repeat the endpoint once to observe and verify the far pose.
        try await Task.sleep(for: .seconds(1))
        guard rig.readyToSave else { XCTFail("Unsettled start. " + rig.note); return }
        let away = limits.nudged(original, horizontal: original.pan > 0 ? -1 : 1, vertical: 0)
        let endpoint = Shot(name: "Trial", pose: away, thumbnail: Data())
        rig.sequence = [endpoint, endpoint, Shot(name:"Return", pose:original, thumbnail:Data())]
        rig.run(seconds: 1)
        try await Task.sleep(for: .seconds(1.5))
        let moved = try camera.read()
        print("Keyframe original",original,"requested",away,"observed",moved)
        XCTAssertTrue(limits.near(moved,away))
        XCTAssertFalse(limits.near(moved,original))
        try await Task.sleep(for: .seconds(2.5)) // Remainder of path plus existing settling window.
        let end = try camera.read()
        print("Keyframe return",end,"save ready",rig.readyToSave)
        returned = limits.near(end, original)
        XCTAssertTrue(returned)
        XCTAssertNil(rig.motion)
        XCTAssertTrue(rig.readyToSave,rig.note)
    }
}

extension HardwareTests {
    /// Observe real detections without calling Rig, writing a movie or keeping faces.
    func testHandsAndFaceObservation() throws {
        guard ProcessInfo.processInfo.environment["OPENPOCKET_VISION"] == "1" else {
            throw XCTSkip("Set OPENPOCKET_VISION=1 with the operator ready to show the two cues.")
        }
        let cameras = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified).devices
            .filter { $0.modelID == "UVC Camera VendorID_11427 ProductID_35" && $0.localizedName.contains("Pocket3") }
        guard cameras.count == 1, let camera = cameras.first else { throw PocketError("Connect one Pocket 3.") }
        let session = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: camera)
        let output = AVCaptureVideoDataOutput()
        let observer = ObservationProbe()
        let found = expectation(description: "Face and held start/stop cues")
        observer.finished = { found.fulfill() }
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(observer, queue: DispatchQueue(label: "org.openpocket.test.inputs"))
        guard session.canAddInput(input) else { throw PocketError("Cannot attach Pocket.") }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw PocketError("Video output unavailable.") }
        session.addOutput(output)
        session.startRunning()
        defer { session.stopRunning() }
        // Existing camera diagnostic observation window.
        wait(for: [found], timeout: 20)
        print("Vision checks", observer.summary)
    }
}

private final class ObservationProbe: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let pipeline = ImagePipeline()
    var finished: (() -> Void)?
    private var gate = GestureGate()
    private var samples = 0
    private var detections = 0
    private var face = false
    private var seen = Set<String>()
    private var fired = Set<String>()
    private let lock = NSLock()
    var summary: String { lock.withLock { "samples \(samples) analyzed \(detections) face \(face) seen \(seen.sorted()) held \(fired.sorted())" } }
    override init() {
        super.init()
        pipeline.onFaces = { [weak self] faces in
            guard let self else { return }
            self.lock.withLock { self.detections += 1; if !faces.isEmpty { self.face = true } }
        }
        pipeline.onHand = { [weak self] hand, time in
            guard let self else { return }
            self.lock.withLock {
                if let hand { self.seen.insert(hand.rawValue) }
                if let cue = self.gate.receive(hand, at: time) { self.fired.insert(cue.rawValue) }
                if self.face && self.fired.count == 2 { self.finished?(); self.finished = nil }
            }
        }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        if let buffer = sample.imageBuffer {
            lock.withLock { samples += 1 }
            pipeline.detect(buffer, faces: true, hands: true, time: sample.presentationTimeStamp.seconds)
        }
    }
}
