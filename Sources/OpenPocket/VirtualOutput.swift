import AVFoundation
import CoreImage
import CoreMediaIO
import PocketKit
import SystemExtensions

/// Optional CMIO output. Nothing is published until the user explicitly starts sharing.
final class VirtualOutput {
    static let uid = "A68D4F22-E684-45F9-B52D-2A85EF65DB92"
    private let device: CMIODeviceID
    private let stream: CMIOStreamID
    private let queue: CMSimpleQueue
    private var pool: CVPixelBufferPool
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
    static func findDevice() -> CMIODeviceID? {
        ids(CMIOObjectID(kCMIOObjectSystemObject), kCMIOHardwarePropertyDevices).first { id in
            var address = address(kCMIODevicePropertyDeviceUID)
            var uid: Unmanaged<CFString>?
            var used: UInt32 = 0
            guard CMIOObjectGetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout.size(ofValue: uid)), &used, &uid) == 0,
                  let value = uid?.takeRetainedValue() else { return false }
            return (value as String).caseInsensitiveCompare(Self.uid) == .orderedSame
        }
    }
    init() throws {
        guard let device = Self.findDevice(),
              let stream = Self.ids(device, kCMIODevicePropertyStreams).first(where: {
                  Self.ids($0, kCMIOStreamPropertyDirection) == [0]
              }) else { throw PocketError("OpenPocket Camera sink unavailable. Check Camera Extensions in System Settings.") }
        self.device = device
        self.stream = stream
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
        self.pool = pool
        var ref: Unmanaged<CMSimpleQueue>?
        guard CMIOStreamCopyBufferQueue(stream, nil, nil, &ref) == noErr, let ref else {
            throw PocketError("Virtual camera queue unavailable.")
        }
        queue = ref.takeRetainedValue()
        let status = CMIODeviceStartStream(device, stream)
        guard status == noErr else { throw PocketError("CMIO start failed (\(status)). Check the camera extension.") }
    }
    deinit { CMIODeviceStopStream(device, stream) }

    func send(_ frame: CIImage, context: CIContext, pts: CMTime) throws {
        let capacity = CMSimpleQueueGetCapacity(queue), count = CMSimpleQueueGetCount(queue)
        guard count < capacity else {
            throw PocketError("Camera extension queue accepts \(capacity) frames, requested \(count + 1). Restart sharing and check the extension.")
        }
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
        let element = Unmanaged.passRetained(sample)
        if CMSimpleQueueEnqueue(queue, element: element.toOpaque()) != noErr {
            element.release()
            throw PocketError("Camera extension rejected a frame. Restart sharing.")
        }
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
