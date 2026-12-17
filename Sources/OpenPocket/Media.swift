import CoreImage
import AVFoundation
import PocketKit

enum Resolution: String, CaseIterable {
    case uhd = "4K", hd = "1080p", portrait = "1080p portrait", small = "720p"
    var size: (Int32, Int32) {
        switch self {
        case .uhd: (3840,2160)
        case .hd: (1920,1080)
        case .portrait: (1080,1920)
        case .small: (1280,720)
        }
    }
}

enum MediaEvent {
    case readings(CameraReadings)
    case sharing(Bool, String?), live(String), issue(String), stopped, meter(AudioLevels), recording, progress(Double,Int,URL), finished(URL?,String)
}

final class Media: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    let pipeline = ImagePipeline()
    var event: (MediaEvent) -> Void = { _ in }
    private let configuration = DispatchQueue(label: "org.openpocket.session", qos: .userInitiated)
    private let samples = DispatchQueue(label: "org.openpocket.samples", qos: .userInitiated)
    private var session: AVCaptureSession?
    private var held: AVCaptureDevice?
    private var previous: (AVCaptureDevice.Format, CMTime, CMTime)?
    private var monitor: AVCaptureAudioPreviewOutput?
    private var look = Look()
    private var dimensions: CMVideoDimensions?
    private var frameDuration = CMTime.invalid
    private var audioSettings: [String: Any]?
    private var output: VirtualOutput?
    func share(_ destination: CameraDestination?) {
        samples.async { [self] in
            do {
                output = try destination.map(VirtualOutput.init)
                event(.sharing(output != nil, nil))
            } catch { output = nil; event(.sharing(false, error.localizedDescription)) }
        }
    }
    private var film: Movie?
    private var drops = 0
    private var waiting = false
    private var readings: CameraReadings?
    private var runtimeObserver: NSObjectProtocol?

    private func publishVirtual(_ image: CIImage) {
        guard let output else { return }
        do { try output.send(image, context: pipeline.context) }
        catch { self.output = nil; event(.sharing(false, error.localizedDescription)) }
    }

    // Keep wireless images out of the USB writer and microphone graph.
    private var conversion: Cube?
    func setLogTransform(_ cube: Cube?) { samples.async { self.conversion = cube } }
    func monitorWireless(_ image: CVPixelBuffer?, color: PocketColor? = nil, sameLUT: Bool = false) {
        samples.async { [self] in
            guard let image else {
                pipeline.publish(nil)
                if output != nil { output = nil; event(.sharing(false, nil)) }
                return
            }
            let frame = CIImage(cvPixelBuffer: image)
            let view = look.wirelessPreview(frame, color: color, conversion: conversion,
                                             sameLUT: sameLUT, warp: pipeline.warp)
            pipeline.publish(view.output, original: view.base, source: .wifi, look: look)
            publishVirtual(view.output)
        }
    }

    func setLook(_ value: Look) { samples.async { self.look = value } }
    private var mix = MacMix()
    func audioMix(_ value: MacMix, listen: Bool) {
        samples.async { self.mix = value }
        configuration.async { self.monitor?.volume = listen ? value.scale : 0 }
    }

    func connect(camera: AVCaptureDevice?, resolution: Resolution, fps: Int, mic: AVCaptureDevice?, listen: Bool) {
        configuration.async { [self] in
            disconnect()
            guard let camera else { event(.stopped); return }
            do {
                let v = AVCaptureVideoDataOutput()
                let a = AVCaptureAudioDataOutput()
                let s = AVCaptureSession()
                let nv12 = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                let source = try AVCaptureDeviceInput(device: camera)
                guard s.canAddInput(source) else { throw PocketError("Cannot connect camera. Check Webcam mode.") }
                s.addInput(source)
                guard s.canAddOutput(v) else { throw PocketError("Video output unavailable.") }
                s.addOutput(v)
                v.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: nv12]
                v.alwaysDiscardsLateVideoFrames = true
                v.setSampleBufferDelegate(self, queue: samples)
                if let mic {
                    let sound = try AVCaptureDeviceInput(device: mic)
                    guard s.canAddInput(sound) else { throw PocketError("Microphone unavailable. Choose another input.") }
                    s.addInput(sound)
                    guard s.canAddOutput(a) else { throw PocketError("Cannot attach microphone output.") }
                    s.addOutput(a)
                    a.setSampleBufferDelegate(self, queue: samples)
                    let speaker = AVCaptureAudioPreviewOutput()
                    guard s.canAddOutput(speaker) else { throw PocketError("Microphone monitoring unavailable.") }
                    s.addOutput(speaker)
                    speaker.volume = listen ? samples.sync { mix.scale } : 0
                    monitor = speaker
                }
                let match = camera.formats.first { f in
                    let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
                    return (d.width,d.height) == resolution.size && CMFormatDescriptionGetMediaSubType(f.formatDescription) == nv12
                }
                guard let format = match, let rate = format.videoSupportedFrameRateRanges.first(where: { Int($0.maxFrameRate.rounded()) == fps }) else {
                    throw PocketError("\(resolution.rawValue) at \(fps) fps unavailable. Choose an advertised frame rate.")
                }
                // On this USB device unlocking before startRunning reverted UHD to 1080 x 1920.
                try camera.lockForConfiguration()
                held = camera
                previous = (camera.activeFormat, camera.activeVideoMinFrameDuration, camera.activeVideoMaxFrameDuration)
                camera.activeFormat = format
                camera.activeVideoMinFrameDuration = rate.minFrameDuration
                camera.activeVideoMaxFrameDuration = rate.minFrameDuration
                session = s
                let expected = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                let audio = mic == nil ? nil : a.recommendedAudioSettingsForAssetWriter(writingTo: .mov)
                // Request float samples after querying the encoder. AVFoundation otherwise mixes PCM-only keys into AAC settings.
                if mic != nil { a.audioSettings = AudioLevels.pcm }
                if mic != nil && audio == nil { throw PocketError("No audio encoder settings available. Select another microphone.") }
                samples.sync {
                    dimensions = expected
                    frameDuration = rate.minFrameDuration
                    audioSettings = audio
                    waiting = true
                }
                runtimeObserver = NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: s, queue: nil) { [weak self] n in
                    let message = (n.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription ?? "Capture interrupted."
                    self?.event(.issue(message))
                    self?.stop(reason: message)
                }
                s.startRunning()
                // Same no-frame observation window used for the webcam diagnostics.
                samples.asyncAfter(deadline: .now() + 20) { [weak self, weak s] in
                    if let self, s?.isRunning == true, self.waiting {
                        self.event(.issue("No frame after 20 s at \(resolution.rawValue) \(fps) fps. Reconnect or select HD."))
                    }
                }
            } catch { disconnect(); event(.issue(error.localizedDescription)) }
        }
    }
    func shutdown(_ completion: @escaping () -> Void) {
        configuration.async {
            self.disconnect()
            DispatchQueue.main.async { completion() }
        }
    }
    private func disconnect() {
        if let runtimeObserver { NotificationCenter.default.removeObserver(runtimeObserver) }
        runtimeObserver = nil
        session?.stopRunning()
        samples.sync {
            if output != nil { output = nil; event(.sharing(false, nil)) }
            if film != nil { finish(reason: "Camera connection changed.") }
            dimensions = nil; audioSettings = nil; waiting = false; readings = nil
            pipeline.publish(nil)
        }
        if let held {
            if held.isConnected, let previous {
                held.activeFormat = previous.0
                held.activeVideoMinFrameDuration = previous.1
                held.activeVideoMaxFrameDuration = previous.2
            }
            held.unlockForConfiguration()
        }
        session = nil; held = nil; previous = nil; monitor = nil
    }
    func begin(_ url: URL, codec: MovieCodec = .hevc) {
        samples.async { [self] in
            guard film == nil, !waiting, let dimensions else { event(.finished(nil,"Wait for live video.")); return }
            do {
                film = try Movie(url: url, dimensions: dimensions, audioSettings: audioSettings, bake: look.bake, frameDuration: frameDuration, codec: codec)
                drops = 0
                event(.recording)
            } catch { event(.finished(nil,error.localizedDescription)) }
        }
    }
    func setPaused(_ value: Bool) { samples.async { self.film?.setPaused(value) } }
    func stop(reason: String? = nil) { samples.async { self.finish(reason: reason) } }
    private func finish(reason: String?) {
        guard let movie = film else { return }
        film = nil
        movie.finish(drops: drops, reason: reason) { [weak self] url, message in self?.event(.finished(url,message)) }
    }
    func captureOutput(_ output: AVCaptureOutput, didDrop sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        if film?.paused == false { drops += 1 }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        do {
            if output is AVCaptureAudioDataOutput {
                guard let levels = AudioLevels(sample) else {
                    throw PocketError("Could not read the microphone samples. Reconnect or select another audio input.")
                }
                event(.meter(levels))
                if let film {
                    let adjusted = try mix.process(sample)
                    guard let output = mix.scale == 1 ? levels : AudioLevels(adjusted) else {
                        throw PocketError("Could not meter adjusted audio.")
                    }
                    try film.appendAudio(adjusted, levels: output)
                }
                return
            }
            guard let buffer = sample.imageBuffer, let dimensions else { return }
            guard CVPixelBufferGetWidth(buffer) == dimensions.width, CVPixelBufferGetHeight(buffer) == dimensions.height else {
                if waiting { event(.issue("Camera delivered a different size. Select another format.")); waiting = false }
                if film != nil { finish(reason: "Frame size changed.") }
                return
            }
            let frame = CIImage(cvPixelBuffer: buffer)
            let current = CameraReadings(properties: frame.properties)
            if readings != current { readings = current; event(.readings(current)) }
            let processed = look.apply(frame, warp: pipeline.warp)
            let preview = look.preview(processed)
            let original = look.preview(frame)
            pipeline.publish(look.compareOriginal ? original : preview, original: original, source: .usb, look: look)
            publishVirtual(look.compareOriginal ? original : preview)
            if waiting { waiting = false; event(.live("\(dimensions.width) × \(dimensions.height)")) }
            if look.gestures {
                pipeline.detect(buffer, faces: false, hands: true, time: sample.presentationTimeStamp.seconds)
            }
            if let film {
                let previous = Int(film.duration)
                try film.appendVideo(sample, processed: processed, context: pipeline.context)
                if Int(film.duration) != previous { event(.progress(film.duration, drops + film.missed, film.url)) }
            }
        } catch { finish(reason: error.localizedDescription) }
    }
}
