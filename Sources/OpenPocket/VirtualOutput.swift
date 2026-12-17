import AVFoundation
import CoreImage
import CoreMediaIO
import PocketKit
import SystemExtensions

enum CameraDestination: String, CaseIterable {
    case openPocket = "OpenPocket Camera"
    case obs = "OBS Virtual Camera"

    var uid: String {
        switch self {
        case .openPocket: "A68D4F22-E684-45F9-B52D-2A85EF65DB92"
        // OBSCameraDeviceUUID in OBS 32.2.1's signed camera extension Info.plist.
        case .obs: "7626645E-4425-469E-9D8B-97E0FA59AC75"
        }
    }

    var setup: String {
        switch self {
        case .openPocket: "Activate the signed OpenPocket extension in Applications, then approve it in System Settings."
        case .obs: "Install OBS and enable OBS Virtual Camera in System Settings → General → Login Items & Extensions → Camera Extensions. Stop virtual output in OBS first."
        }
    }
}

/// Optional CMIO output. Nothing is published until the user explicitly starts sharing.
final class VirtualOutput {
    private let device: CMIODeviceID
    private let stream: CMIOStreamID
    private let queue: CMSimpleQueue
    private let pool: CVPixelBufferPool
    static let size = CGSize(width: 1920, height: 1080)
    private static let duration = CMTime(value: 1, timescale: 30)

    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: UInt32(selector), mScope: UInt32(kCMIOObjectPropertyScopeGlobal), mElement: UInt32(kCMIOObjectPropertyElementMain))
    }
    private static func ids(_ object: CMIOObjectID, _ selector: Int) -> [UInt32] {
        var address = address(selector)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(object, &address, 0, nil, &size) == 0, size > 0 else { return [] }
        var values = [UInt32](repeating: 0, count: Int(size) / MemoryLayout<UInt32>.stride)
        var used: UInt32 = 0
        let result = values.withUnsafeMutableBytes { bytes in
            CMIOObjectGetPropertyData(object, &address, 0, nil, size, &used, bytes.baseAddress!)
        }
        guard result == 0, used == size else { return [] }
        return values
    }
    static func findDevice(_ destination: CameraDestination) -> CMIODeviceID? {
        ids(CMIOObjectID(kCMIOObjectSystemObject), kCMIOHardwarePropertyDevices).first { id in
            var address = address(kCMIODevicePropertyDeviceUID)
            var uid: Unmanaged<CFString>?
            var used: UInt32 = 0
            guard CMIOObjectGetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout.size(ofValue: uid)), &used, &uid) == 0,
                  let value = uid?.takeRetainedValue() else { return false }
            return (value as String).caseInsensitiveCompare(destination.uid) == .orderedSame
        }
    }
    init(_ destination: CameraDestination) throws {
        guard let device = Self.findDevice(destination),
              let stream = Self.ids(device, kCMIODevicePropertyStreams).first(where: {
                  Self.ids($0, kCMIOStreamPropertyDirection) == [0]
              }) else { throw PocketError("\(destination.rawValue) sink unavailable. " + destination.setup) }
        self.device = device
        self.stream = stream
        self.pool = try Self.makePool()
        var ref: Unmanaged<CMSimpleQueue>?
        // Register a queue callback even though our producer is capture-driven.
        // A nil callback unregisters the reader on the OBS CMIO sink.
        let queueStatus = CMIOStreamCopyBufferQueue(stream, { _,_,_ in }, nil, &ref)
        guard queueStatus == noErr, let ref else {
            throw PocketError("Virtual camera queue unavailable (\(queueStatus)). Stop other senders and restart sharing.")
        }
        queue = ref.takeRetainedValue()
        let status = CMIODeviceStartStream(device, stream)
        guard status == noErr else { throw PocketError("CMIO start failed (\(status)). Check the camera extension.") }
    }
    deinit { CMIODeviceStopStream(device, stream) }

    static func makePool() throws -> CVPixelBufferPool {
        var pool: CVPixelBufferPool?
        let attributes: [String:Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(Self.size.width),
            kCVPixelBufferHeightKey as String: Int(Self.size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferMetalCompatibilityKey as String: true]
        guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess, let pool else {
            throw PocketError("Unable to allocate virtual camera buffer pool.")
        }
        return pool
    }

    static func sample(_ frame: CIImage, context: CIContext, pool: CVPixelBufferPool, pts: CMTime) throws -> CMSampleBuffer {
        var value: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &value) == kCVReturnSuccess, let value else {
            throw PocketError("Virtual camera allocation failed. Stop sharing and free memory.")
        }
        let bounds = CGRect(origin: .zero, size: Self.size)
        let scale = min(bounds.width / frame.extent.width, bounds.height / frame.extent.height)
        let scaled = frame.transformed(by: .init(scaleX: scale, y: scale))
        let centered = scaled.transformed(by: .init(translationX: bounds.midX - scaled.extent.midX,
                                                   y: bounds.midY - scaled.extent.midY))
        let image = centered.composited(over: CIImage(color: .black).cropped(to: bounds))
        context.render(image, to: value, bounds: bounds, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var description: CMVideoFormatDescription?
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: Self.duration, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: value, formatDescriptionOut: &description) == noErr,
              let description, CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: value,
                formatDescription: description, sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let sample else {
            throw PocketError("Could not package virtual camera frame.")
        }
        return sample
    }

    private var lastSent: CMTime?
    private var blockedSince: CMTime?

    func send(_ frame: CIImage, context: CIContext) throws {
        let pts = CMClockGetTime(CMClockGetHostTimeClock())
        let capacity = CMSimpleQueueGetCapacity(queue), count = CMSimpleQueueGetCount(queue)
        // Both CMIO sinks have a single slot. Skip late frames rather than
        // blocking the recorder. Use the existing camera response window to
        // distinguish normal backpressure from a stalled consumer.
        guard count < capacity else {
            if let blockedSince, (pts - blockedSince).seconds >= PocketLink.replyWindow {
                throw PocketError("Virtual camera stalled for \(PocketLink.replyWindow) s. Queue holds \(capacity) frames, requested \(count + 1). Close other senders and restart sharing.")
            }
            if blockedSince == nil { blockedSince = pts }
            return
        }
        blockedSince = nil
        let slot = CMTimeConvertScale(pts, timescale: Self.duration.timescale, method: .roundTowardZero)
        if let lastSent, slot <= lastSent { return }
        let sample = try Self.sample(frame, context: context, pool: pool, pts: pts)
        let element = Unmanaged.passRetained(sample)
        if CMSimpleQueueEnqueue(queue, element: element.toOpaque()) != noErr {
            element.release()
            throw PocketError("Camera extension rejected a frame. Restart sharing.")
        }
        lastSent = slot
    }
}

final class ExtensionInstaller: NSObject, ObservableObject, OSSystemExtensionRequestDelegate {
    @Published var note = ""
    var identifier: String? {
        let folder = Bundle.main.bundleURL.appending(path: "Contents/Library/SystemExtensions")
        return (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
            .first { $0.pathExtension == "systemextension" }.flatMap { Bundle(url: $0)?.bundleIdentifier }
    }
    func activate() {
        guard let identifier else { return }
        let request = OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: identifier, queue: .main)
        request.delegate = self
        note = "Requesting extension activation…"
        OSSystemExtensionManager.shared.submitRequest(request)
    }
    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) { note = "Approve OpenPocket Camera in System Settings." }
    func request(_ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties,
                 withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction { .replace }
    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) { note = error.localizedDescription }
    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        note = result == .completed ? "Activation completed. Start sharing to send frames." : "Restart your Mac to complete activation."
    }
}
