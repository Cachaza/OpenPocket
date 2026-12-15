import CoreMedia
import CoreMediaIO
import CoreVideo
import Dispatch
import Foundation

private enum CameraProfile {
    static let deviceID = UUID(uuidString: "A68D4F22-E684-45F9-B52D-2A85EF65DB92")!
    static let sourceStreamID = UUID(uuidString: "61A2FF0F-7C34-43A9-BE16-C2E5FC53AA15")!
    static let sinkStreamID = UUID(uuidString: "204F3911-E613-41F5-B113-67CB488181C7")!
    static let width = 1920
    static let height = 1080
    static let frameDuration = CMTime(value: 1, timescale: 30)
}

private func makeVideoFormat() throws -> CMIOExtensionStreamFormat {
    var description: CMVideoFormatDescription?
    let status = CMVideoFormatDescriptionCreate(
        allocator: kCFAllocatorDefault,
        codecType: kCVPixelFormatType_32BGRA,
        width: Int32(CameraProfile.width),
        height: Int32(CameraProfile.height),
        extensions: nil,
        formatDescriptionOut: &description
    )
    guard status == noErr, let description else {
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
    return CMIOExtensionStreamFormat(
        formatDescription: description,
        maxFrameDuration: CameraProfile.frameDuration,
        minFrameDuration: CameraProfile.frameDuration,
        validFrameDurations: [CameraProfile.frameDuration]
    )
}

private class CameraStreamSource: NSObject, CMIOExtensionStreamSource {
    let format: CMIOExtensionStreamFormat

    init(format: CMIOExtensionStreamFormat) {
        self.format = format
    }

    var formats: [CMIOExtensionStreamFormat] { [format] }

    var availableProperties: Set<CMIOExtensionProperty> {
        [.streamActiveFormatIndex, .streamFrameDuration, .streamMaxFrameDuration]
    }

    func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionStreamProperties {
        let result = CMIOExtensionStreamProperties(dictionary: [:])
        result.activeFormatIndex = 0
        result.frameDuration = CameraProfile.frameDuration
        result.maxFrameDuration = CameraProfile.frameDuration
        return result
    }

    func setStreamProperties(_ streamProperties: CMIOExtensionStreamProperties) throws {
        // The extension advertises one fixed 1080p BGRA format at 30 fps.
    }

    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool { true }
    func startStream() throws {}
    func stopStream() throws {}
}

private final class CameraSinkStreamSource: CameraStreamSource {
    private static let bufferQueueSize = 1
    private static let buffersRequiredForStartup = 1

    private weak var inputStream: CMIOExtensionStream?
    private let outputStream: CMIOExtensionStream
    private let lock = NSLock()
    private var client: CMIOExtensionClient?
    private var running = false
    private var forwardingTask: Task<Void, Never>?

    init(format: CMIOExtensionStreamFormat, outputStream: CMIOExtensionStream) {
        self.outputStream = outputStream
        super.init(format: format)
    }

    func attach(inputStream: CMIOExtensionStream) {
        self.inputStream = inputStream
    }

    override func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool {
        lock.lock()
        if let currentClient = self.client, currentClient.clientID != client.clientID {
            lock.unlock()
            return false
        }
        self.client = client
        lock.unlock()
        return true
    }

    override var availableProperties: Set<CMIOExtensionProperty> {
        super.availableProperties.union([.streamSinkBufferQueueSize, .streamSinkBuffersRequiredForStartup])
    }

    override func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionStreamProperties {
        let result = try super.streamProperties(forProperties: properties)
        result.sinkBufferQueueSize = Self.bufferQueueSize
        result.sinkBuffersRequiredForStartup = Self.buffersRequiredForStartup
        return result
    }

    override func startStream() throws {
        lock.lock()
        guard !running, let client else {
            lock.unlock()
            return
        }
        running = true
        forwardingTask = Task { [weak self] in
            guard let self else { return }
            await self.forwardSamples(from: client)
        }
        lock.unlock()
    }

    override func stopStream() throws {
        lock.lock()
        running = false
        client = nil
        let task = forwardingTask
        forwardingTask = nil
        lock.unlock()
        task?.cancel()
    }

    func disconnect(client: CMIOExtensionClient) {
        lock.lock()
        guard self.client?.clientID == client.clientID else {
            lock.unlock()
            return
        }
        running = false
        self.client = nil
        let task = forwardingTask
        forwardingTask = nil
        lock.unlock()
        task?.cancel()
    }

    private func isRunning() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return running && !Task.isCancelled
    }

    private func forwardSamples(from client: CMIOExtensionClient) async {
        guard let inputStream else { return }
        while isRunning() {
            do {
                let (sampleBuffer, sequenceNumber, discontinuity, _) = try await inputStream.consumeSampleBuffer(from: client)
                guard isRunning() else { return }

                let hostTime = CMClockGetTime(CMClockGetHostTimeClock())
                let nanoseconds = CMTimeConvertScale(hostTime, timescale: 1_000_000_000, method: .default).value
                let hostTimeInNanoseconds = UInt64(max(0, nanoseconds))
                outputStream.send(
                    sampleBuffer,
                    discontinuity: discontinuity,
                    hostTimeInNanoseconds: hostTimeInNanoseconds
                )
                inputStream.notifyScheduledOutputChanged(CMIOExtensionScheduledOutput(
                    sequenceNumber: sequenceNumber,
                    hostTimeInNanoseconds: hostTimeInNanoseconds
                ))
            } catch {
                return
            }
        }
    }
}

private final class CameraDeviceSource: NSObject, CMIOExtensionDeviceSource {
    let sinkStream: CMIOExtensionStream
    let sourceStream: CMIOExtensionStream
    private let sinkStreamSource: CameraSinkStreamSource
    private let sourceStreamSource: CameraStreamSource

    init(format: CMIOExtensionStreamFormat) {
        let sourceStreamSource = CameraStreamSource(format: format)
        let sourceStream = CMIOExtensionStream(
            localizedName: "Camera",
            streamID: CameraProfile.sourceStreamID,
            direction: .source,
            clockType: .hostTime,
            source: sourceStreamSource
        )
        let sinkStreamSource = CameraSinkStreamSource(format: format, outputStream: sourceStream)
        let sinkStream = CMIOExtensionStream(
            localizedName: "Camera Input",
            streamID: CameraProfile.sinkStreamID,
            direction: .sink,
            clockType: .hostTime,
            source: sinkStreamSource
        )

        self.sourceStreamSource = sourceStreamSource
        self.sinkStreamSource = sinkStreamSource
        self.sourceStream = sourceStream
        self.sinkStream = sinkStream
        super.init()
        sinkStreamSource.attach(inputStream: sinkStream)
    }

    var availableProperties: Set<CMIOExtensionProperty> { [.deviceModel] }

    func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionDeviceProperties {
        let result = CMIOExtensionDeviceProperties(dictionary: [:])
        result.model = "OpenPocket Camera"
        return result
    }

    func setDeviceProperties(_ deviceProperties: CMIOExtensionDeviceProperties) throws {
        // Device identity and model are fixed for this extension.
    }

    func disconnect(client: CMIOExtensionClient) {
        sinkStreamSource.disconnect(client: client)
    }
}

private final class CameraProviderSource: NSObject, CMIOExtensionProviderSource {
    let device: CMIOExtensionDevice
    private let deviceSource: CameraDeviceSource

    init(format: CMIOExtensionStreamFormat) throws {
        let deviceSource = CameraDeviceSource(format: format)
        let device = CMIOExtensionDevice(
            localizedName: "OpenPocket Camera",
            deviceID: CameraProfile.deviceID,
            legacyDeviceID: nil,
            source: deviceSource
        )
        try device.addStream(deviceSource.sinkStream)
        try device.addStream(deviceSource.sourceStream)
        self.device = device
        self.deviceSource = deviceSource
    }

    var availableProperties: Set<CMIOExtensionProperty> { [.providerName, .providerManufacturer] }

    func connect(to client: CMIOExtensionClient) throws {}
    func disconnect(from client: CMIOExtensionClient) {
        deviceSource.disconnect(client: client)
    }

    func providerProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionProviderProperties {
        let result = CMIOExtensionProviderProperties(dictionary: [:])
        result.name = "OpenPocket"
        result.manufacturer = "OpenPocket"
        return result
    }

    func setProviderProperties(_ providerProperties: CMIOExtensionProviderProperties) throws {
        // Provider identity is fixed for this extension.
    }
}

do {
    let info = Bundle.main.infoDictionary?[CMIOExtensionInfoDictionaryKey] as? [String: Any]
    guard let serviceName = info?[CMIOExtensionMachServiceNameKey] as? String, !serviceName.isEmpty else {
        fatalError("Info.plist must define CMIOExtension.CMIOExtensionMachServiceName.")
    }

    let source = try CameraProviderSource(format: makeVideoFormat())
    let provider = CMIOExtensionProvider(source: source, clientQueue: nil)
    try provider.addDevice(source.device)
    CMIOExtensionProvider.startService(provider: provider)
    dispatchMain()
} catch {
    fputs("OpenPocket Camera extension failed to start: \(error.localizedDescription)\n", stderr)
    exit(EXIT_FAILURE)
}
