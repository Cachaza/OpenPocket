import XCTest
@testable import PocketKit
@testable import OpenPocket
import PocketMCP

final class PocketLinkTests: XCTestCase {
    // Independent wire samples from the diagnostic encoder, session 0x1234.
    private let header: [UInt8] = [34,128,52,18,128,113,1,116]
    private let locked: [UInt8] = [85,17,4,146,1,2,6,160,192,2,165,0,1,5,160,78,254]
    private let idle: [UInt8] = [85,17,4,146,1,2,6,160,192,2,165,0,0,5,160,146,164]

    func testAutofocusEncodingIsIndependentOfZoom() throws {
        var bytes = [UInt8](repeating: 0, count: 47)
        XCTAssertNil(PocketFocusMode(lensState: bytes))
        for mode in PocketFocusMode.allCases {
            let code: UInt8 = mode == .single ? 1 : 2
            let setting = CameraSetting.focusMode(mode)
            XCTAssertEqual(setting.command, 0x24)
            XCTAssertEqual(try setting.payload(current: nil), [code])
            XCTAssertNil(setting.query)
            for value in [code, 0xb0 | code] {
                bytes[0] = value
                XCTAssertNil(PocketLens(bytes))
                XCTAssertEqual(PocketFocusMode(lensState: bytes), mode)
            }
        }
        XCTAssertNil(PocketFocusMode(lensState: Array(bytes.dropLast())))
        XCTAssertNil(PocketFocusMode(lensState: bytes + [0]))
        bytes[0] = 0xff
        XCTAssertNil(PocketFocusMode(lensState: bytes))
    }

    @MainActor func testFocusRequiresMatchingAckAndLensReportInEitherOrder() throws {
        var results = [Bool]()
        let link = PocketLink { if case .settingResult(_, let confirmed) = $0 { results.append(confirmed) } }
        // Replay the datalink handshake and inbound DUML frames without a socket.
        var encoder = LinkEncoder(session: 0x1234, base: 0x7180)
        try link.process(XCTUnwrap(LinkPacket(encoder.hello(), session: encoder.session)))
        try link.process(XCTUnwrap(LinkPacket(Data(header + [UInt8](repeating: 0, count: 26)), session: encoder.session)))
        func receive(_ id: UInt16, _ code: UInt8, _ body: [UInt8], source: UInt8 = 1, group: UInt8 = 2, flags: UInt8 = 0xc0) throws {
            var message = Array(TelemetryDecoder.cameraPacket(sequence: id, command: code, payload: body,
                                                            receiver: source, group: group, flags: flags).dropLast(2))
            message.swapAt(4,5)
            let crc = TelemetryDecoder.checksum(message[...], seed: UInt16(0x3692), polynomial: 0x8408)
            message += [UInt8(truncatingIfNeeded: crc), UInt8(crc >> 8)]
            var packet: [UInt8] = [UInt8(message.count + 8),0x80,0x34,0x12,0,0,3]
            packet.append(packet.reduce(0,^))
            try link.process(XCTUnwrap(LinkPacket(Data(packet + message), session: encoder.session)))
        }
        func report(_ value: UInt8) throws {
            let name = Array("cam_lens_state".utf8)
            var topic = [UInt8](repeating: 0, count: 15)
            topic[0] = 2; topic[1] = 6; topic[13] = UInt8(name.count)
            topic += name + [0,0,0,0,0,0,47,0,value]
            try receive(0, 0x99, topic + [UInt8](repeating: 0, count: 46), source: 0x28, group: 0, flags: 0)
        }
        let name = Array("OsmoPocket3-Test".utf8)
        try receive(0xa000, 7, [0,UInt8(name.count)] + name, source: 7, group: 7)
        try receive(0xa001, 0xa5, [0,0,0,0])
        XCTAssertThrowsError(try link.apply(.focusMode(.single)))
        try report(0xb2)
        XCTAssertThrowsError(try link.apply(.focusMode(.continuous)))
        // Startup reserves one refresh ID and four topic subscriptions after status.
        try link.apply(.focusMode(.single))
        try receive(0xa007, 0x24, [0])
        try report(0xb2)
        XCTAssertTrue(results.isEmpty)
        try report(0xb1)
        XCTAssertEqual(results, [true])
        try link.apply(.focusMode(.continuous))
        try report(0xb2)
        try receive(0xa007, 0x24, [0])
        XCTAssertEqual(results, [true])
        try receive(0xa008, 0x24, [0])
        try link.apply(.focusMode(.single))
        try receive(0xa009, 0x24, [1])
        try report(0xb1)
        XCTAssertEqual(results, [true,true,false])
    }

    func testReplyCanEchoPreviousTargetWhileIdle() throws {
        let messages = LinkMessage.parse([1,2,3] + locked + idle)
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages.first?.sequence, 0xa006)
        XCTAssertEqual(CameraTracking(reply: messages[0].payload), .locked(nil))
        XCTAssertEqual(CameraTracking(reply: messages[1].payload), .idle)
        var decoder = TelemetryDecoder()
        XCTAssertEqual(decoder.receive(Data(locked+idle)), [.tracking(.locked(nil)), .tracking(.idle)])
        for i in locked.indices {
            var damaged = locked
            damaged[i] ^= 1
            XCTAssertTrue(LinkMessage.parse(damaged).isEmpty)
        }
        XCTAssertTrue(LinkMessage.parse(Array(locked.dropLast())).isEmpty)
    }

    func testCommandChainIsIndependentOfAcksAndWraps() throws {
        var enc = LinkEncoder(session: 0x1234, base: 0x7180)
        let hello = try XCTUnwrap(LinkPacket(enc.hello(), session: 0x1234))
        XCTAssertEqual(hello.body.count, 40)
        XCTAssertEqual(hello.body.prefix(2), [128,113])
        XCTAssertEqual(hello.kind, 0)
        let cursor: [UInt8] = [248,255,1,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0]
        let bytes = Data(header+cursor)
        XCTAssertNil(LinkPacket(bytes, session: 1))
        XCTAssertNil(LinkPacket(bytes.dropLast(), session: 0x1234))
        var bad = bytes
        bad[7] ^= 1
        XCTAssertNil(LinkPacket(bad, session: 0x1234))
        enc.observe(try XCTUnwrap(LinkPacket(bytes, session: 0x1234)))
        XCTAssertTrue(enc.started)
        let first = try XCTUnwrap(LinkPacket(enc.command(TelemetryDecoder.trackingQuery), session: 0x1234))
        XCTAssertEqual(first.sequence, 0)
        XCTAssertEqual(first.body.prefix(4), [248,255,0,0])
        let ack = try XCTUnwrap(LinkPacket(enc.acknowledge(), session: 0x1234))
        XCTAssertEqual(ack.kind, 4)
        XCTAssertEqual(ack.sequence, 0x7188)
        XCTAssertEqual(ack.body, [1,0,1,0,0,0,0,0,2,0,2,0,0,0,0,0,3,0,3,0,0,0,0,0,0,0])
        let next = try XCTUnwrap(LinkPacket(enc.command(TelemetryDecoder.trackingQuery), session: 0x1234))
        XCTAssertEqual(next.sequence, 8)
        XCTAssertEqual(next.body.prefix(12), [0,0,8,0,0,0,0,0,1,1,0,0])
        XCTAssertEqual(Data(next.body.dropFirst(12)), TelemetryDecoder.trackingQuery)
    }

    func testIdentityChecksAndToolBoundaries() throws {
        let name = "OsmoPocket3-TEST"
        let p: [UInt8] = [0,UInt8(name.utf8.count)] + Array(name.utf8)
        XCTAssertEqual(PocketLink.pocketName(p[...]), name)
        XCTAssertNil(PocketLink.pocketName(p.dropLast()))
        XCTAssertNil(PocketLink.pocketName([0,3,65,66,67]))
        let link = PocketLink { _ in XCTFail("No camera connected") }
        XCTAssertThrowsError(try link.select(ControlInput.centerTarget))
        XCTAssertThrowsError(try link.select(nil))
        XCTAssertNoThrow(try Tool.validate("dji_tracking", ["action":"check"]))
        XCTAssertThrowsError(try Tool.validate("dji_tracking", ["action":"start_recording"]))
    }

    func testCornerDragRoundTripsInEveryOrientation() throws {
        let size = CGSize(width: 800, height: 450)
        let visible = CGRect(x: 0.125, y: 0.25, width: 0.25, height: 0.5)
        for t in 0..<4 {
            for mirror in [true,false] {
                for drag in [CGRect(x:100,y:112.5,width:200,height:225),CGRect(x:300,y:337.5,width:-200,height:-225)] {
                    let region = try ControlInput.cameraBox(drag, size: size, turns: t, mirrored: mirror)
                    XCTAssertEqual(ControlInput.displayBox(region, turns:t, mirrored:mirror),visible)
                    XCTAssertEqual(try TelemetryDecoder.trackingSelection(region, sequence: 1).count, 34)
                }
            }
        }
        XCTAssertThrowsError(try ControlInput.cameraBox(.zero, size:size, turns:0, mirrored:false))
        XCTAssertThrowsError(try ControlInput.cameraBox(CGRect(x:0,y:0,width:1,height:400),size:size,turns:0,mirrored:false))
        let oversized = try ControlInput.cameraBox(CGRect(x:-100,y:-100,width:1000,height:700),size:size,turns:0,mirrored:false)
        XCTAssertEqual(oversized,CGRect(x:0,y:0,width:1,height:1))
    }
}

extension PocketLinkTests {
    func testPocketWhiteBalanceReadbackAndSettingBytes() throws {
        // Observed automatic, manual and restored replies over Wi-Fi while USB was live.
        let auto = try XCTUnwrap(PocketWhiteBalance(reply: [0,0,20,0,0,0]))
        let manual = try XCTUnwrap(PocketWhiteBalance(reply: [0,6,21,0,0,0]))
        let back = try XCTUnwrap(PocketWhiteBalance(reply: [0,0,21,0,0,0]))
        XCTAssertTrue(auto.automatic)
        XCTAssertEqual(auto.manualKelvin, 2000)
        XCTAssertEqual(manual.manualKelvin, 2100)
        let change = CameraSetting.whiteBalance(kelvin: 2100)
        XCTAssertEqual(change.command, 0x2c)
        XCTAssertEqual(try change.payload(current: auto), [6,21,0,0,0])
        XCTAssertTrue(change.matches(manual))
        XCTAssertFalse(change.matches(back))
        XCTAssertEqual(try CameraSetting.automaticWhiteBalance.payload(current: manual), [0,21,0,0,0])
        XCTAssertTrue(CameraSetting.automaticWhiteBalance.matches(back))
        XCTAssertThrowsError(try CameraSetting.automaticWhiteBalance.payload(current: nil))
        for bad in [1900, 2050, 10100, Int.max] {
            XCTAssertThrowsError(try CameraSetting.whiteBalance(kelvin: bad).payload(current: auto))
        }
        for bad: [UInt8] in [[0xe1], [0,6,20], [0,6,19,0,0,0], [0,1,20,0,0,0], [0,0,20,0,0,1]] {
            XCTAssertNil(PocketWhiteBalance(reply: bad[...]))
        }
    }

    func testExposureReportAndCommands() throws {
        // Capture header, first 22 bytes and zero padding for unused topic fields.
        let header: [UInt8] = [2,6,0,0,0xf4,3,0,0,0,0,0,68,0,14,0] + Array("cam_expo_param".utf8)
            + [0,0,0,0,0,0,44,0]
        var payload = [UInt8](repeating: 0, count: 44)
        payload.replaceSubrange(16...21, with: [0x32,0x0f,0,0,0x1e,0x80])
        for (byte, thirds) in [(0x10,0),(0x11,1),(0x07,-9),(0x19,9)] {
            payload[6] = UInt8(byte)
            let value = try XCTUnwrap(CameraExposure(topic: (header+payload)[...]))
            XCTAssertEqual(value.compensationThirds, thirds)
            XCTAssertEqual(value.iso, 3890)
            XCTAssertEqual(value.shutterLabel, "1/30 s")
            let change = CameraSetting.compensation(thirds: thirds)
            XCTAssertEqual(change.command, 0x2e)
            XCTAssertEqual(try change.payload(current: nil), [UInt8(byte)])
        }
        payload[6] = 255
        XCTAssertNil(CameraExposure(topic: (header+payload)[...])?.compensationThirds)
        for bad in [-10,10,Int.min] { XCTAssertThrowsError(try CameraSetting.compensation(thirds: bad).payload(current: nil)) }
        let link = PocketLink { _ in XCTFail("No camera connected") }
        XCTAssertThrowsError(try link.apply(.compensation(thirds: 0)))
        XCTAssertNoThrow(try Tool.validate("camera_setting", ["action":"autoWhiteBalance"]))
        XCTAssertThrowsError(try Tool.validate("camera_setting", ["kelvin":2100.5]))
        XCTAssertThrowsError(try Tool.validate("camera_setting", ["action":"record"]))
    }
}
