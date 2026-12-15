import AVFoundation

// One second of video on each side gives comparable fps windows. Use the same
// no-progress observation window as OpenPocketCine's 2vuy webcam experiment.
let requestedPixel = CommandLine.arguments.last == "--uyvy"
    ? kCVPixelFormatType_422YpCbCr8 : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
let stallWindow: TimeInterval = 20
let second = CMTime(value: 1, timescale: 1)
func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw NSError(domain: "PocketProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

final class Recorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let queue = DispatchQueue(label: "pocket.samples")
    let done = DispatchSemaphore(value: 0)
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    let probe = Process()
    var start: CMTime?
    var previous: CMTime?
    var finishedProbeAt: CMTime?
    var largestGap = 0.0
    var appended = 0, dropped = 0, backpressure = 0
    var failure: String?
    var stopped = false
    var lastProgress = Date()

    init(url: URL, tool: String, args: [String]) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.hevc,
                                       AVVideoWidthKey: 3840, AVVideoHeightKey: 2160]
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        super.init()
        try require(writer.canAdd(input), "Unsupported HEVC settings")
        writer.add(input)
        probe.executableURL = URL(fileURLWithPath: tool)
        probe.arguments = args
        try require(writer.startWriting(), writer.error?.localizedDescription ?? "Writer failed to start")
    }

    func stop(_ message: String? = nil) {
        guard !stopped else { return }
        stopped = true
        failure = message
        done.signal()
    }

    func captureOutput(_ output: AVCaptureOutput, didDrop sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        if !stopped { dropped += 1 }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !stopped else { return }
        let pts = sample.presentationTimeStamp
        if start == nil {
            guard let image = sample.imageBuffer else { return stop("No image buffer") }
            let w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image)
            let pixel = CVPixelBufferGetPixelFormatType(image)
            print("Delivered", w, h, String(format:"%08x", pixel))
            guard w == 3840 && h == 2160 && pixel == requestedPixel else {
                return stop("Unexpected format, skipping USB test")
            }
            writer.startSession(atSourceTime: pts)
            start = pts
        }
        if let previous {
            guard pts > previous else { return stop("Non-monotonic timestamps") }
            largestGap = max(largestGap, (pts - previous).seconds)
        }
        previous = pts
        lastProgress = Date()
        if input.isReadyForMoreMediaData {
            guard input.append(sample) else { return stop(writer.error?.localizedDescription ?? "Append failed") }
            appended += 1
        } else { backpressure += 1 }
        guard let start, pts - start >= second else { return }
        if probe.processIdentifier == 0 {
            do {
                print("USB start at PTS offset", (pts - start).seconds)
                try probe.run()
            } catch { stop(error.localizedDescription) }
        } else if !probe.isRunning {
            if finishedProbeAt == nil { finishedProbeAt = pts; print("USB end by PTS offset", (pts - start).seconds) }
            if let end = finishedProbeAt, pts - end >= second { stop() }
        }
    }
}

func capture() throws {
    var args = CommandLine.arguments
    if args.last == "--uyvy" { args.removeLast() }
    try require(args.count >= 3, "Usage: capture NEW.mov /absolute/path/to/uvc [probe options] [--uyvy]")
    let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified).devices
        .filter { $0.modelID == "UVC Camera VendorID_11427 ProductID_35" && $0.localizedName.contains("Pocket3") }
    try require(devices.count == 1, "Expected one OsmoPocket3, found \(devices.count). Connect one Pocket 3 in Webcam mode.")
    try require(AVCaptureDevice.authorizationStatus(for: .video) == .authorized, "Allow camera access for the host in System Settings")
    let camera = devices[0]
    let session = AVCaptureSession()
    let source = try AVCaptureDeviceInput(device: camera)
    let output = AVCaptureVideoDataOutput()
    session.beginConfiguration()
    try require(session.canAddInput(source), "Cannot attach Pocket")
    session.addInput(source)
    try require(session.canAddOutput(output), "Cannot attach video output")
    session.addOutput(output)
    guard let format = camera.formats.first(where: {
        let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
        return d.width == 3840 && d.height == 2160 && CMFormatDescriptionGetMediaSubType($0.formatDescription) == requestedPixel
    }), let rate = format.videoSupportedFrameRateRanges.max(by: { $0.maxFrameRate < $1.maxFrameRate }) else {
        return try require(false, "No matching UHD format. Inspect formats.swift")
    }
    output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: requestedPixel]
    session.commitConfiguration()
    try camera.lockForConfiguration()
    let old = (camera.activeFormat, camera.activeVideoMinFrameDuration, camera.activeVideoMaxFrameDuration)
    camera.activeFormat = format
    camera.activeVideoMinFrameDuration = rate.minFrameDuration
    camera.activeVideoMaxFrameDuration = rate.minFrameDuration
    defer {
        session.stopRunning()
        if camera.isConnected {
            camera.activeFormat = old.0
            camera.activeVideoMinFrameDuration = old.1
            camera.activeVideoMaxFrameDuration = old.2
        }
        camera.unlockForConfiguration()
    }
    output.alwaysDiscardsLateVideoFrames = true
    print("Requested UHD", String(format: "%08x", requestedPixel), "fps", rate.maxFrameRate)
    let recorder = try Recorder(url: URL(fileURLWithPath: args[1]), tool: args[2], args: Array(args.dropFirst(3)))
    output.setSampleBufferDelegate(recorder, queue: recorder.queue)
    session.startRunning()
    print("Active matches request", camera.activeFormat == format, "frame duration", camera.activeVideoMinFrameDuration.seconds)
    while recorder.done.wait(timeout: .now() + stallWindow) == .timedOut {
        recorder.queue.sync {
            let age = Date().timeIntervalSince(recorder.lastProgress)
            if age >= stallWindow {
                recorder.stop("No frame progress for \(age)s (limit \(stallWindow)s). Recheck Webcam mode and format.")
            }
        }
    }
    session.stopRunning()
    recorder.queue.sync {}
    if recorder.probe.isRunning { recorder.probe.waitUntilExit() }
    if let reason = recorder.failure { recorder.writer.cancelWriting(); try require(false, reason) }
    recorder.input.markAsFinished()
    let written = DispatchSemaphore(value: 0)
    recorder.writer.finishWriting { written.signal() }
    written.wait()
    try require(recorder.writer.status == .completed, recorder.writer.error?.localizedDescription ?? "File incomplete")
    print("appended", recorder.appended, "dropped", recorder.dropped, "backpressure", recorder.backpressure,
          "largest PTS gap (s)", recorder.largestGap)
    try require(recorder.probe.terminationStatus == 0, "USB probe failed")
}
do { try capture() } catch { print(error.localizedDescription); exit(EXIT_FAILURE) }
