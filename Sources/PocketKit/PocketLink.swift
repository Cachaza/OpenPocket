import Foundation
import Network
import CoreVideo

// Pocket 3 datalink. See docs/standalone.md and docs/camera-tracking.md.
struct LinkPacket {
    let kind: UInt8
    let sequence: UInt16
    let body: [UInt8]

    init?(_ data: Data, session: UInt16) {
        let b = Array(data)
        guard b.count >= 8, b.word(0) & 0x3fff == b.count, b.word(0) & 0x8000 != 0,
              b.word(2) == session, b.prefix(8).reduce(0,^) == 0 else { return nil }
        sequence = b.word(4); kind = b[6]; body = Array(b.dropFirst(8))
    }
}

private extension Array where Element == UInt8 {
    func word(_ i: Int) -> UInt16 { UInt16(self[i]) | UInt16(self[i+1]) << 8 }
    mutating func add(_ n: UInt16) { append(UInt8(truncatingIfNeeded: n)); append(UInt8(n >> 8)) }
}

struct LinkEncoder {
    let session: UInt16
    let base: UInt16
    private var link: UInt16 = 0
    private var data: UInt16
    private var count: UInt8 = 0
    private var video: UInt16 = 0
    private var inbound: UInt16
    private var outbound: UInt16
    private(set) var started = false

    init(session: UInt16, base: UInt16) {
        self.session = session; self.base = base
        data = base; inbound = base; outbound = base
    }

    private func packet(_ kind: UInt8, _ sequence: UInt16, _ bytes: [UInt8]) -> Data {
        var header = [UInt8]()
        header.add(0x8000 | UInt16(bytes.count + 8)); header.add(session); header.add(sequence)
        header.append(kind); header.append(header.reduce(0,^))
        return Data(header + bytes)
    }

    mutating func hello() -> Data {
        // Observed channel descriptors and protocol trailer, Osmo Client §5.3.
        var body = [UInt8]()
        body.add(base)
        for (first,second): (UInt16,UInt16) in [(100,100),(256,400),(20,100)] {
            body.add(first); body.add(second); body.add(1472); body.add(20); body.append(0); body.add(100)
        }
        body += [1,1,4,1,2]
        defer { link &+= 8 }
        return packet(0, link, body)
    }

    mutating func observe(_ p: LinkPacket) {
        if p.kind == 1, p.body.count >= 26 {
            if !started {
                data = p.body.word(0); link = base &+ 8; started = true
            }
            video = p.body.word(2); inbound = p.body.word(10); outbound = p.body.word(18)
        } else if p.kind == 3 { inbound = p.sequence }
        else if p.kind == 2 { video = p.sequence }
    }

    mutating func acknowledge() -> Data {
        var body = [UInt8]()
        for cursor in [video,inbound,outbound] {
            body.add(cursor); body.add(cursor); body += [0,0,0,0]
        }
        body += [0,0]
        defer { link &+= 8 }
        return packet(4, link, body)
    }

    mutating func command(_ frame: Data) -> Data {
        var body = [UInt8]()
        body.add(data); data &+= 8; body.add(data)
        body += [0,0,0,0,count,1,0,0]; count &+= 1
        return packet(5, data, body + frame)
    }
}

struct LinkMessage {
    let source, flags, group, code: UInt8
    let sequence: UInt16
    let payload: ArraySlice<UInt8>

    // Link packets can contain multiple complete DUML messages after cursors.
    static func parse(_ b: [UInt8]) -> [Self] {
        var result = [Self](), i = 0
        while i + 13 <= b.count {
            let length = Int(b.word(i+1) & 1023), end = i + length
            guard b[i] == 0x55, b[i+2] >> 2 == 1, length >= 13, end <= b.count,
                  TelemetryDecoder.checksum(b[i..<(i+3)], seed: UInt8(0x77), polynomial: 0x8c) == b[i+3],
                  TelemetryDecoder.checksum(b[i..<(end-2)], seed: UInt16(0x3692), polynomial: 0x8408) == b.word(end-2)
            else { i += 1; continue }
            if b[i+5] == 2 {
                result.append(Self(source: b[i+4], flags: b[i+8], group: b[i+9], code: b[i+10],
                                   sequence: b.word(i+6), payload: b[(i+11)..<(end-2)]))
            }
            i = end
        }
        return result
    }
}

/// One camera session. Control and packet ordering run on the main queue.
/// VideoToolbox decoding runs separately. Nothing is replayed across sessions.
public final class PocketLink {
    public enum Event {
        case connected(String)
        case videoStatus(PocketVideoStatus?)
        case videoFormat(PocketVideoFormat?)
        case color(PocketColor?)
        case sdResult(String, Bool)
        case latestClip(Result<PocketClip,Error>)
        case picture(CVPixelBuffer)
        case previewMessage(String)
        case tracking(CameraTracking)
        case attitude(WirelessPose?)
        case selectionReply(UInt8)
        case exposureMode(UInt8)
        case channels(PocketChannels?)
        case mic(PocketMicState?)
        case exposure(CameraExposure)
        case whiteBalance(PocketWhiteBalance?)
        case settingResult(String, Bool)
        case lens(PocketLens?)
        case focusMode(PocketFocusMode?)
        case meter(PocketMeter?)
        case failed(String)
    }

    private let event: (Event) -> Void
    private var socket: NWConnection?
    private var clock: DispatchSourceTimer?
    private var encoder = LinkEncoder(session: .random(in: 0x1000..<0xfffe),
                                      base: UInt16.random(in: 0x1000..<0xf000) & 0xfff8)
    private var handshake = false
    private var identity: String?
    private var identityRequest: UInt16?
    private var statusRequest: UInt16?
    private var queries = [UInt8:UInt16]()
    // Separate startup queries by one control-channel acknowledgement interval.
    // Back-to-back requests sometimes lost white balance or channel readback.
    private static let ackInterval = DispatchTimeInterval.milliseconds(25)
    private var balance: PocketWhiteBalance?
    private var manual: Bool?
    private var lens: PocketLens?
    private var focusMode: PocketFocusMode?
    private var optics: (id: UInt16, command: UInt8, factor: Double?)?
    private var meterTime: Date?
    private var compensation: Int?
    private var audioChannels: PocketChannels?
    private var mic: PocketMicState?
    private var pending: (sequence: UInt16, setting: CameraSetting, stage: Stage)?
    private enum Stage { case readingAudio, writing, confirming }
    private var selection: (id: UInt16, clear: Bool)?
    private var lastPacket = Date()
    private var sequence: UInt16 = 0xa000
    private var deadline: DispatchWorkItem?
    // Osmo Client §5.3–4 handshake cadence and acknowledgement interval.
    private static let handshakeInterval = 0.35
    private static let handshakeAttempts = 30
    static let connectionWindow = handshakeInterval * Double(handshakeAttempts)
    // OpenCine DjiAppleControlExchange uses a 2 s command watchdog.
    public static let replyWindow = 2.0

    private var receivedMode = false
    private var videoStatus: PocketVideoStatus?
    private var pose: WirelessPose?
    private var poseTime = Date.distantPast
    private var trackingIdle = false
    private var lastStatus = Date.distantPast
    private var color: PocketColor?
    private var recordingRequest: (id: UInt16, start: Bool)?
    private var assembler = PictureAssembler()
    private var decoder: WirelessDecoder?
    private var presence: DispatchSourceTimer?
    private var lastImage = Date.distantPast
    private var lastVideoPacket = Date.distantPast
    private var draining = false
    private var previewWaiting = true
    private var unacknowledged = [(sequence: UInt16, packet: Data, sent: Date, aim: Bool)]()
    private var lastResend = Date.distantPast

    // Osmo Client §§5.5 and 12. During live view a lost data packet
    // causes the camera to ignore every later packet, including stop.
    // A rapid reconnect also dropped packets before the first mode push.
    // Protect startup and Video within one session, never replay a control
    // request with a new sequence or across a disconnect.
    private func maintainVideoLink() {
        let now = Date()
        if let meterTime, now.timeIntervalSince(meterTime) > Self.replyWindow {
            self.meterTime = nil; event(.meter(nil))
        }
        if pose != nil && now.timeIntervalSince(poseTime) > WirelessPose.freshness {
            pose = nil; event(.attitude(nil))
        }
        if videoStatus != nil && now.timeIntervalSince(lastStatus) > Self.replyWindow {
            videoStatus = nil; event(.videoStatus(nil))
        }
        // The Pocket can keep an encoder running across sessions. VideoToolbox
        // rejects inter frames without the initial IDR (-12909). Let the old
        // stream go quiet, then restart only the monitor, preserving SD state.
        if draining {
            if now.timeIntervalSince(lastVideoPacket) > Self.replyWindow, videoStatus?.isVideo == true {
                draining = false
                startMonitor()
            }
        } else if decoder != nil && now.timeIntervalSince(lastImage) > Self.replyWindow {
            draining = true
            presence?.cancel(); presence = nil
            decoder = nil; assembler = PictureAssembler()
            lastVideoPacket = now
            event(.previewMessage("Waiting for a fresh camera keyframe…"))
        }
        guard let oldest = unacknowledged.first else { return }
        guard now.timeIntervalSince(oldest.sent) < Self.replyWindow else {
            fail("Pocket stopped acknowledging commands. Check SD recording on the camera and reconnect.")
            return
        }
        if now.timeIntervalSince(max(lastResend, oldest.sent)) >= 0.3 {
            lastResend = now
            // Do not replay old pointer positions after a stall or after DJI takes control.
            // The link uses ordered sequence numbers, so a lost aim requires reconnect.
            for entry in unacknowledged where !entry.aim { transmit(entry.packet) }
        }
    }

    private static let appRole: [UInt8] = {
        var role = [UInt8](repeating: 0, count: 62)
        role.replaceSubrange(1...3, with: "APP".utf8)
        role[41] = 2; role[50] = 2; role[51] = 8
        return role
    }()

    private func startMonitor() {
        guard decoder == nil, !draining, identity != nil else { return }
        lastImage = Date()
        previewWaiting = true
        event(.previewMessage("Waiting for wireless video…"))
        decoder = WirelessDecoder { [weak self] result in
            guard let self, self.decoder != nil else { return }
            switch result {
            case .success(let image):
                self.lastImage = Date(); self.previewWaiting = false; self.event(.picture(image))
            case .failure(let error):
                if self.previewWaiting { self.event(.previewMessage(error.localizedDescription)) }
            }
        }
        let heartbeat: [UInt8] = [0x17,0,0x46,0x23,0x7c,65,80,80,0,0,0,0,0,2]
        let registration: [(UInt8,UInt8,UInt8,UInt8,[UInt8])] = [
            (0x48,0,0x81,0x80,Self.appRole), (0x28,0,0x88,0x40,heartbeat),
            (3,3,0xda,0x40,[5,255,255,255,255]), (1,2,0x68,0x40,[8]),
            (8,9,0xa8,0x40,[0,4,2,0,0,0,0,0,0,0])
        ]
        // 30 ms between encoder setup messages and 1 s presence cadence
        // from Osmo Client's Pocket session, exercised by the hardware probe.
        for (index, item) in registration.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now()+0.03*Double(index)) { [weak self, weak decoder] in
                guard let self, let decoder, self.decoder === decoder else { return }
                self.send(self.encoder.command(TelemetryDecoder.cameraPacket(sequence: self.next(), command: item.2,
                    payload: item.4, receiver: item.0, group: item.1, flags: item.3)))
            }
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        presence = timer
        timer.schedule(deadline: .now()+1, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self, self.decoder != nil else { return }
            self.send(self.encoder.command(TelemetryDecoder.cameraPacket(sequence: self.next(), command: 0x88,
                payload: heartbeat, receiver: 0x28, group: 0)))
        }
        timer.resume()
    }

    private func endMonitor() {
        draining = false
        presence?.cancel(); presence = nil
        decoder = nil; assembler = PictureAssembler()
        if recordingRequest != nil { finishSD("Video mode changed. Check SD recording on the camera.") }
    }

    private var clipRequest: UInt16?
    public func requestLatestClip() throws {
        guard identity != nil, let status = videoStatus, status.isVideo, status.state == .idle, !status.writing,
              recordingRequest == nil, clipRequest == nil, status.storage != nil,
              Date().timeIntervalSince(lastStatus) < Self.replyWindow else {
            throw PocketError("Wait for an idle Pocket with a mounted SD card.")
        }
        let id = next()
        clipRequest = id
        send(encoder.command(TelemetryDecoder.cameraPacket(sequence: id, command: 0x26,
            payload: PocketClip.request(counter: id), group: 0)))
        DispatchQueue.main.asyncAfter(deadline: .now()+Self.replyWindow) { [weak self] in
            guard let self, self.clipRequest == id else { return }
            self.clipRequest = nil
            self.event(.latestClip(.failure(PocketError("No media listing. Reconnect and try again."))))
        }
    }

    public func recordOnCard(_ start: Bool) throws {
        guard identity != nil, let status = videoStatus, Date().timeIntervalSince(lastStatus) < Self.replyWindow,
              status.isVideo else { throw PocketError("Wait for a live Video mode report from the Pocket.") }
        guard recordingRequest == nil else { throw PocketError("Wait for the camera to confirm the previous SD command.") }
        if start {
            guard status.canStart, pending == nil, optics == nil else {
                throw PocketError("Starting requires an idle Pocket, confirmed settings and writable SD capacity. Check the card and camera.")
            }
        } else if !status.canStop { throw PocketError("The Pocket has not reported an active SD recording.") }
        let id = next()
        recordingRequest = (id,start)
        send(encoder.command(TelemetryDecoder.cameraPacket(sequence: id, command: 2, payload: [start ? 1 : 0])))
        DispatchQueue.main.asyncAfter(deadline: .now()+Self.replyWindow) { [weak self] in
            guard let self, self.recordingRequest?.id == id else { return }
            self.finishSD("No SD confirmation. Check the Pocket before trying again.")
        }
    }

    private func finishSD(_ message: String, confirmed: Bool = false) {
        recordingRequest = nil
        event(.sdResult(message, confirmed))
    }

    public init(event: @escaping (Event) -> Void) { self.event = event }

    public func connect() {
        guard socket == nil, !encoder.started else { return }
        let params = NWParameters.udp
        params.requiredInterfaceType = .wifi
        let connection = NWConnection(host: "192.168.2.1", port: 9004, using: params)
        socket = connection
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, self.socket != nil else { return }
            switch state {
            case .ready: self.begin()
            case .failed(let reason): self.fail(reason.localizedDescription)
            case .waiting(let reason) where self.handshake: self.fail(reason.localizedDescription)
            default: break
            }
        }
        connection.start(queue: .main)
        let budget = Self.connectionWindow
        DispatchQueue.main.asyncAfter(deadline: .now()+budget) { [weak self] in
            if let self, self.identity == nil {
                self.fail("No Pocket 3 reply. Join its Wi-Fi, allow Local Network access and reconnect.")
            }
        }
    }

    public func disconnect() {
        clock?.cancel(); clock = nil; deadline?.cancel(); deadline = nil
        socket?.stateUpdateHandler = nil; socket?.cancel(); socket = nil
        endMonitor()
        unacknowledged.removeAll()
        pending = nil
        focusMode = nil
        identity = nil
    }
    deinit { disconnect() }

    private func fail(_ message: String) {
        guard socket != nil else { return }
        disconnect()
        event(.failed(message))
    }

    private func begin() {
        guard clock == nil else { return }
        guard case let .hostPort(host, _)? = socket?.currentPath?.localEndpoint,
              case .ipv4(let address) = host, address.rawValue.starts(with: [192,168,2]) else {
            fail("Join the Pocket 3 Wi-Fi network in macOS, then reconnect."); return
        }
        receive()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        clock = timer
        timer.schedule(deadline: .now(), repeating: Self.handshakeInterval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if self.handshake {
                if Date().timeIntervalSince(self.lastPacket) > Self.replyWindow {
                    self.fail("Pocket Wi-Fi stopped responding. Check tracking on the camera and reconnect.")
                } else { self.maintainVideoLink(); self.send(self.encoder.acknowledge()) }
            } else { self.send(self.encoder.hello()) }
        }
        timer.resume()
    }

    private func send(_ packet: Data, aim: Bool = false) {
        if !receivedMode || decoder != nil || draining, packet[6] == 5 {
            unacknowledged.append((UInt16(packet[4]) | UInt16(packet[5]) << 8,packet,Date(),aim))
        }
        transmit(packet)
    }

    private func transmit(_ packet: Data) {
        socket?.send(content: packet, completion: .contentProcessed { [weak self] error in
            if let error { self?.fail(error.localizedDescription) }
        })
    }

    private func receive() {
        socket?.receiveMessage { [weak self] data, _, _, error in
            guard let self, self.socket != nil else { return }
            if let error { self.fail(error.localizedDescription); return }
            if let data, let p = LinkPacket(data, session: self.encoder.session) { self.process(p) }
            self.receive()
        }
    }

    private func next() -> UInt16 {
        defer { sequence = sequence == .max ? 1 : sequence + 1 }
        return sequence
    }

    func process(_ packet: LinkPacket) {
        if !handshake {
            guard packet.kind == 0 else { return }
            handshake = true
            clock?.schedule(deadline: .now() + Self.ackInterval, repeating: Self.ackInterval)
        }
        lastPacket = Date()
        let first = !encoder.started
        encoder.observe(packet)
        if packet.kind == 1, packet.body.count >= 26,
           let index = unacknowledged.firstIndex(where: { $0.sequence == packet.body.word(18) }) {
            unacknowledged.removeFirst(index+1)
        }
        if packet.kind == 2 {
            lastVideoPacket = Date()
            if let decoder, let picture = assembler.receive(packet.body, sequence: packet.sequence) { decoder.submit(picture) }
            return
        }
        guard encoder.started else { return }
        if first {
            let seq = next()
            identityRequest = seq
            send(encoder.command(TelemetryDecoder.cameraPacket(sequence: seq, command: 7, payload: [], receiver: 7, group: 7)))
        }
        guard packet.kind == 1 || packet.kind == 3 else { return }
        for message in LinkMessage.parse(packet.body) { handle(message) }
    }

    static func pocketName(_ payload: ArraySlice<UInt8>) -> String? {
        guard payload.count > 2, payload.first == 0, Int(payload.dropFirst().first!) == payload.count-2,
              let name = String(bytes: payload.dropFirst(2), encoding: .utf8),
              name.lowercased().hasPrefix("osmopocket3-"),
              !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return name
    }

    private func handle(_ m: LinkMessage) {
        if m.flags == 0x40, m.group == 0, m.code == 0x81 {
            // 62-byte app role record, Osmo Client §3.4.
            send(encoder.command(TelemetryDecoder.cameraPacket(sequence: m.sequence, command: m.code,
                 payload: Self.appRole, receiver: m.source, group: 0, flags: 0x80)))
            return
        }
        if m.group == 7, m.code == 7, m.source == 7, m.sequence == identityRequest, m.flags & 0x80 != 0 {
            identityRequest = nil
            guard let name = Self.pocketName(m.payload) else { fail("Unexpected camera Wi-Fi identity. Select the Pocket 3 network."); return }
            identity = name
            event(.connected(name))
            readStatus()
            refreshSettings()
            // On a fresh session the Pocket sometimes returned E1 to the
            // initial reads. Recheck missing values after the command window.
            // Never replay a setting write or start a polling loop.
            DispatchQueue.main.asyncAfter(deadline: .now()+Self.replyWindow) { [weak self] in
                guard let self, self.balance == nil || self.manual == nil || self.audioChannels == nil else { return }
                self.refreshSettings()
            }
            // Osmo Client §5.6. Subscription 0x6A00 goes to the topic service.
            for (index, key) in ["cam_expo_param", "cam_audio_status_v2", "cam_image_effect", "cam_lens_state"].enumerated() {
                let name = Array(key.utf8)
                let topic: [UInt8] = [2,2,0,0,UInt8(index),0x6a,0,0,0,0,0,UInt8(name.count+6),0,UInt8(name.count),0]
                send(encoder.command(TelemetryDecoder.cameraPacket(sequence: next(), command: 0x99,
                     payload: topic + name + [0,0,0,0], receiver: 0x28, group: 0)))
            }
            return
        }
        guard identity != nil else { return }
        if m.group == 0, m.code == 0x26, m.sequence == clipRequest, m.flags & 0x80 != 0,
           let code = m.payload.first, code != 0 {
            clipRequest = nil
            event(.latestClip(.failure(PocketError("Pocket declined the media listing (code \(code)). Wait for idle and retry."))))
            return
        }
        if let id = clipRequest, m.group == 0, m.code == 0x27 {
            let chunk = Array(m.payload)
            guard chunk.count >= 10, chunk.starts(with: [0x4a,1]), chunk.word(4) == id else { return }
            clipRequest = nil
            // The one-entry response is a single final data chunk on Pocket 3.
            // Never interpret a partial or out-of-order listing as a file.
            guard chunk.word(6) == 0, chunk.word(2) == UInt16(chunk.count) | 0x1000,
                  let clip = PocketClip(manifest: Array(chunk.dropFirst(10))) else {
                event(.latestClip(.failure(PocketError("The newest entry is not a supported single MP4. Use card import."))))
                return
            }
            event(.latestClip(.success(clip)))
            return
        }
        if m.source == 4, m.group == 4, m.code == 5, m.flags == 0 {
            let current = WirelessPose(attitude: m.payload)
            poseTime = Date()
            if pose != current { pose = current; event(.attitude(current)) }
            return
        }
        if m.source == 0x28, m.group == 0, m.code == 0x99, m.flags == 0 {
            if let reading = CameraExposure(topic: m.payload) {
                compensation = reading.compensationThirds
                event(.exposure(reading))
                if let pending, pending.stage == .confirming, case .compensation(let requested) = pending.setting,
                   requested == compensation { finishSetting("Exposure confirmed by Pocket", confirmed: true) }
            } else if let bytes = topicData("cam_image_effect", m.payload), bytes.count == 16 {
                let value = PocketColor(rawValue: bytes[2])
                if value != color { color = value; event(.color(value)) }
            } else if let bytes = topicData("cam_lens_state", m.payload) {
                let mode = PocketFocusMode(lensState: bytes)
                if mode != focusMode { focusMode = mode; event(.focusMode(mode)) }
                confirmFocusMode()
                let current = PocketLens(bytes)
                if lens != current { lens = current; event(.lens(current)) }
                if let factor = optics?.factor, let current, abs((current.factor * PocketLens.unit).rounded() - (factor * PocketLens.unit).rounded()) <= 1 {
                    optics = nil
                    event(.settingResult("Zoom confirmed by Pocket", true))
                }
            } else if let bytes = topicData("cam_audio_status_v2", m.payload) {
                meterTime = Date()
                event(.meter(PocketMeter(bytes)))
                let value = PocketMicState(topic: m.payload)
                if value != mic { mic = value; event(.mic(value)) }
            }
            return
        }
        guard m.group == 2, m.source == 1 else { return }
        if m.code == 0x80, m.flags == 0, let status = PocketVideoStatus(push: m.payload) {
            receivedMode = true
            lastStatus = Date()
            let changed = status != videoStatus
            if let previous = videoStatus, previous.mode != status.mode {
                focusMode = nil
                event(.focusMode(nil))
                if case .focusMode = pending?.setting { finishSetting("Camera mode changed. Check autofocus on the Pocket.") }
            }
            videoStatus = status
            if status.isVideo && decoder == nil { startMonitor() }
            else if !status.isVideo && (decoder != nil || draining) { endMonitor(); event(.previewMessage("Select Video on the Pocket.")) }
            if let request = recordingRequest,
               request.start ? status.state == .recording : (status.state == .idle && !status.writing) {
                finishSD(request.start ? "Recording on the Pocket" : "Pocket stopped and is idle", confirmed: true)
            }
            // Deliver the final idle edge only after releasing recordingRequest.
            if changed { event(.videoStatus(status)) }
            return
        }
        if m.code == 0x89, m.flags == 0, let state = CameraTracking(push: m.payload) {
            // A push may precede the status reply. Do not treat it as confirmation of a clear.
            if let selection, !selection.clear, Array(m.payload).word(5) == selection.id {
                self.selection = nil; deadline?.cancel()
                event(.selectionReply(0))
            }
            trackingIdle = state == .idle
            event(.tracking(state)); return
        }
        guard m.flags & 0x80 != 0 else { return }
        if let request = optics, request.id == m.sequence, request.command == m.code, let result = m.payload.first {
            if result != 0 {
                optics = nil
                event(.settingResult("Pocket declined the lens request (code \(result)). Check camera mode.", false))
            } else if request.factor == nil {
                optics = nil
                event(.settingResult("Focus point accepted · Check sharpness in preview", true))
            }
            return
        }
        if m.code == 2, m.sequence == recordingRequest?.id, let code = m.payload.first, code != 0 {
            finishSD("Pocket rejected the SD command (code \(code)). Check the card and mode.")
            return
        }
        if let change = pending, change.stage == .writing,
           m.sequence == change.sequence, m.code == change.setting.command, let result = m.payload.first {
            guard result == 0 else {
                finishSetting("Pocket rejected the change (code \(result)). Refresh settings.")
                return
            }
            pending?.stage = .confirming
            confirmFocusMode()
            if let code = change.setting.query { query(code) }
            return
        }
        if queries[m.code] == m.sequence {
            queries[m.code] = nil
            handleRead(m.code, reply: Array(m.payload))
            return
        }
        switch m.code {
        case 0xa6 where m.sequence == selection?.id:
            guard let status = m.payload.first else { return }
            event(.selectionReply(status))
            if status != 0 { selection = nil; deadline?.cancel() }
            readStatus()
        case 0xa5 where m.sequence == statusRequest:
            statusRequest = nil
            guard let state = CameraTracking(reply: m.payload) else { return }
            if let selection {
                // In our trials clear echoed the previous ID, not the clear sequence.
                switch state {
                case .locked where !selection.clear && Array(m.payload).word(2) == selection.id, .idle where selection.clear:
                    self.selection = nil; deadline?.cancel()
                default: return
                }
            }
            trackingIdle = state == .idle
            event(.tracking(state))
        default: break
        }
    }

    private func query(_ code: UInt8) {
        let id = next()
        queries[code] = id
        send(encoder.command(TelemetryDecoder.cameraPacket(sequence: id, command: code,
              payload: code == 0x8e ? [0,1,0x20,0] : [])))
    }

    private func handleRead(_ code: UInt8, reply: [UInt8]) {
        switch code {
        case 0x19: event(.videoFormat(PocketVideoFormat(reply: reply)))
        case 0x43:
            color = reply.count == 2 && reply[0] == 0 ? PocketColor(rawValue: reply[1]) : nil
            event(.color(color))
        case 0x2d:
            balance = PocketWhiteBalance(reply: reply[...])
            event(.whiteBalance(balance))
        case 0x1f:
            manual = reply == [0,4,0] ? true : reply == [0,1,0] ? false : nil
            event(.exposureMode(manual.map { $0 ? 4 : 1 } ?? 0))
        case 0x8e:
            audioChannels = PocketChannels(reply: reply)
            event(.channels(audioChannels))
        default: break
        }
        guard let change = pending, change.setting.query == code else { return }
        if change.stage == .readingAudio {
            // Read immediately before writing. A different transmitter state or
            // an unknown layout must never be patched with cached bytes.
            guard let block = PocketAudioBlock(reply: reply), block.state == mic else {
                finishSetting("Microphone reports disagree. Check the connected transmitter and refresh.")
                return
            }
            do {
                let payload = try change.setting.payload(current: balance, audio: block)
                pending?.stage = .writing
                writeSetting(change.setting, payload, id: change.sequence)
            } catch { finishSetting(error.localizedDescription) }
            return
        }
        guard change.stage == .confirming else { return }
        let matched: Bool
        switch change.setting {
        case .manualExposure(let requested): matched = manual == requested
        case .automaticWhiteBalance, .whiteBalance: matched = balance.map(change.setting.matches) == true
        case .color(let profile): matched = color == profile
        case .channels(let value): matched = audioChannels == value
        case .iso(let value):
            matched = CameraSetting.sensitivities.firstIndex(of: value).map { reply == [0,UInt8($0+2)] } == true
        case .shutter(let n): matched = reply == [0,1,UInt8(truncatingIfNeeded: n),UInt8(n >> 8) | 0x80,0]
        case .micMuted(let muted): matched = PocketAudioBlock(reply: reply)?.state.muted == muted
        case .micGain(let gain): matched = PocketAudioBlock(reply: reply)?.state.gain == gain
        case .compensation, .focusMode: return
        }
        finishSetting(matched ? "Setting confirmed by Pocket" : "Readback did not match. Check the Pocket and refresh.", confirmed: matched)
    }

    private var refreshID: UInt16?
    public func refreshSettings() {
        guard identity != nil, pending == nil else { return }
        let id = next()
        refreshID = id
        func read(_ codes: ArraySlice<UInt8>) {
            guard let code = codes.first, refreshID == id, pending == nil, identity != nil else { return }
            query(code)
            if codes.count > 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.ackInterval) { read(codes.dropFirst()) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.ackInterval) { read([0x1f, 0x2d, 0x8e, 0x19, 0x43]) }
    }

    private func writeSetting(_ setting: CameraSetting, _ bytes: [UInt8], id: UInt16) {
        send(encoder.command(TelemetryDecoder.cameraPacket(sequence: id, command: setting.command, payload: bytes)))
    }

    public func apply(_ setting: CameraSetting) throws {
        guard identity != nil else { throw PocketError("Connect Wi-Fi control first.") }
        guard pending == nil, optics == nil else { throw PocketError("Wait for the Pocket to confirm the previous change.") }
        guard recordingRequest == nil else { throw PocketError("Wait for SD confirmation first.") }
        switch setting {
        case .focusMode(let mode):
            guard let focusMode else { throw PocketError("Wait for the Pocket’s autofocus report.") }
            guard mode != focusMode else { throw PocketError("The Pocket already reports \(mode.rawValue).") }
            guard trackingIdle, selection == nil else { throw PocketError("Stop tracking and wait for idle before changing autofocus.") }
        case .color:
            guard color != nil, videoStatus?.isVideo == true, videoStatus?.state == .idle, videoStatus?.writing == false else {
                throw PocketError("Choose Video on the Pocket and wait for an idle camera and a known colour profile.")
            }
        case .compensation:
            guard manual == false, compensation != nil else { throw PocketError("Check Auto exposure on the Pocket and refresh.") }
        case .manualExposure:
            guard manual != nil else { throw PocketError("Refresh the exposure mode first.") }
        case .iso, .shutter:
            guard manual == true else { throw PocketError("Select Manual exposure and wait for confirmation first.") }
        case .channels:
            guard audioChannels != nil else { throw PocketError("Refresh to check the Pocket audio channels.") }
        case .micMuted, .micGain:
            guard mic != nil else { throw PocketError("No compatible Pocket microphone report. Check the transmitter.") }
        case .whiteBalance, .automaticWhiteBalance:
            guard balance != nil else { throw PocketError("Refresh the Pocket’s white balance first.") }
        }
        let id = next()
        if setting.command == 0x9f {
            if case .micGain(let value) = setting { try CameraSetting.validateGain(value) }
            pending = (id, setting, .readingAudio)
            query(0xa0)
        } else {
            let payload = try setting.payload(current: balance)
            pending = (id, setting, .writing)
            writeSetting(setting, payload, id: id)
        }
        DispatchQueue.main.asyncAfter(deadline: .now()+Self.replyWindow) { [weak self] in
            guard let self, self.pending?.sequence == id else { return }
            self.finishSetting("No confirmation. Check the Pocket before trying again.")
            self.refreshSettings()
        }
    }

    // The lens update can precede the ACK. Since writes only start from a
    // different known mode, a match always requires a new camera report.
    private func confirmFocusMode() {
        guard let pending, pending.stage == .confirming,
              case .focusMode(let mode) = pending.setting, mode == focusMode else { return }
        finishSetting("\(mode.rawValue) confirmed by Pocket", confirmed: true)
    }

    private func finishSetting(_ message: String, confirmed: Bool = false) {
        pending = nil
        event(.settingResult(message, confirmed))
    }

    public func setLens(zoom: Double? = nil, focus: CGPoint? = nil) throws {
        guard identity != nil, videoStatus?.isVideo == true, decoder != nil, !previewWaiting,
              Date().timeIntervalSince(lastStatus) < Self.replyWindow, let lens else {
            throw PocketError("Wait for a live Video preview and Pocket lens report.")
        }
        guard pending == nil, optics == nil, recordingRequest == nil, selection == nil, trackingIdle else {
            throw PocketError("Stop tracking and wait for pending changes before adjusting the lens.")
        }
        let command: UInt8, bytes: [UInt8]
        if let zoom, focus == nil { command = 0xb8; bytes = try lens.target(zoom) }
        else if let focus, zoom == nil { command = 0x30; bytes = try PocketLens.focus(focus) }
        else { throw PocketError("Select one lens action, zoom or focus.") }
        let id = next()
        optics = (id, command, zoom)
        send(encoder.command(TelemetryDecoder.cameraPacket(sequence: id, command: command, payload: bytes)))
        DispatchQueue.main.asyncAfter(deadline: .now()+Self.replyWindow) { [weak self] in
            guard let self, self.optics?.id == id else { return }
            self.optics = nil
            self.event(.settingResult("No lens confirmation. Check the Pocket.", false))
        }
    }

    public func readStatus() {
        guard identity != nil else { return }
        let seq = next()
        statusRequest = seq
        send(encoder.command(TelemetryDecoder.trackingStatus(sequence: seq)))
    }

    public func aim(pan: Int, tilt: Int) throws {
        guard identity != nil, videoStatus?.isVideo == true, decoder != nil, !previewWaiting,
              Date().timeIntervalSince(lastStatus) < Self.replyWindow else {
            throw PocketError("Wait for a live wireless Video preview.")
        }
        guard trackingIdle, selection == nil else { throw PocketError("Stop tracking and wait for the Pocket to report idle.") }
        guard let pose, Date().timeIntervalSince(poseTime) <= WirelessPose.freshness else {
            throw PocketError("Wait for fresh wireless gimbal readings.")
        }
        let bytes = try pose.target(pan: pan, tilt: tilt)
        send(encoder.command(TelemetryDecoder.cameraPacket(sequence: next(), command: 0x14, payload: bytes,
            receiver: 4, group: 4, flags: 0)), aim: true)
    }

    public func select(_ box: CGRect?) throws {
        guard identity != nil else { throw PocketError("Connect to your Pocket 3 Wi-Fi first.") }
        if box != nil, case .focusMode = pending?.setting { throw PocketError("Wait for autofocus mode confirmation before tracking.") }
        let id = next()
        let frame = try TelemetryDecoder.trackingSelection(box, sequence: id)
        selection = (id, box == nil)
        deadline?.cancel()
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.selection?.id == id else { return }
            self.fail("No matching DJI tracking confirmation. Check the Pocket screen and reconnect.")
        }
        deadline = check
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.replyWindow, execute: check)
        send(encoder.command(frame))
    }
}
