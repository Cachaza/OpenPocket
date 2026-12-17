import XCTest
@testable import OpenPocket
@testable import PocketKit
import CoreVideo
import CoreImage
import AppKit
import Combine
import PocketMCP

final class WirelessScenesTests: XCTestCase {
    // Measured frame and controls from the wireless framing and native Video checks.
    private let frame = WirelessFrame(pan: 193, tilt: -118, zoom: 1, format: "4K", fps: 30)
    private let automatic = WirelessSettings(colour: PocketColor.normal.rawValue, exposure: .auto(thirds: 2),
                                              kelvin: nil, channels: PocketChannels.stereo.rawValue,
                                              mic: .init(gain: 0, muted: false))
    private let manual = WirelessSettings(colour: PocketColor.dLogM.rawValue, exposure: .manual(iso: 100, shutter: 60),
                                           kelvin: 4200, channels: PocketChannels.mono.rawValue,
                                           mic: .init(gain: 1, muted: true))

    func testFocusModeInRecordingPresetsIsOptionalAndPreflighted() throws {
        let legacy = try JSONDecoder().decode(WirelessSettings.self, from: JSONEncoder().encode(automatic))
        XCTAssertNil(legacy.focusMode)
        var saved = automatic, current = automatic
        saved.focusMode = .single
        current.focusMode = .continuous
        XCTAssertTrue(try legacy.changes(from: current, fps: frame.fps).isEmpty)
        XCTAssertTrue(try saved.changes(from: saved, fps: frame.fps).isEmpty)
        XCTAssertThrowsError(try saved.changes(from: legacy, fps: frame.fps))
        let decoded = try JSONDecoder().decode(WirelessSettings.self, from: JSONEncoder().encode(saved))
        XCTAssertTrue(decoded.summary.contains("AF-S"))
        XCTAssertEqual(try decoded.changes(from: current, fps: frame.fps), [.focusMode(.single)])
    }

    func testAtomicRoundTripAndDeviceSeparation() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try WirelessSceneBook.key("OsmoPocket3-First")
        let second = try WirelessSceneBook.key("OsmoPocket3-Second")
        XCTAssertThrowsError(try WirelessSceneBook.key("OsmoPocket3-"))
        XCTAssertThrowsError(try WirelessSceneBook.key("OtherCamera"))
        var book = try WirelessSceneBook.load(identity: first, folder: folder)
        XCTAssertFalse(book.automatic)
        book.scenes.append(WirelessScene(id: UUID(), name: "Desk", frame: frame, thumbnail: Data("sample".utf8), settings: manual))
        book.automatic = true; book.last = frame
        try book.save(folder: folder)
        XCTAssertEqual(try WirelessSceneBook.load(identity: first, folder: folder), book)
        let other = try WirelessSceneBook.load(identity: second, folder: folder)
        XCTAssertTrue(other.scenes.isEmpty)
        XCTAssertFalse(other.automatic)
        XCTAssertNil(other.last)
        try FileManager.default.copyItem(at: folder.appending(path: first + ".json"), to: folder.appending(path: second + ".json"))
        XCTAssertThrowsError(try WirelessSceneBook.load(identity: second, folder: folder))
        book.last = WirelessFrame(pan: Int.max, tilt: 0, zoom: nil, format: "4K", fps: 30)
        try book.save(folder: folder)
        XCTAssertThrowsError(try WirelessSceneBook.load(identity: first, folder: folder))
    }

    func testOnlyMatchingMeasuredFramesConfirm() {
        XCTAssertTrue(frame.matches(WirelessFrame(pan: 192, tilt: -119, zoom: 1, format: "4K", fps: 30)))
        XCTAssertFalse(frame.matches(WirelessFrame(pan: 191, tilt: -118, zoom: 1, format: "4K", fps: 30)))
        XCTAssertFalse(frame.matches(WirelessFrame(pan: 193, tilt: -118, zoom: 2, format: "4K", fps: 30)))
        XCTAssertFalse(frame.matches(WirelessFrame(pan: 193, tilt: -118, zoom: 1, format: "4K", fps: 60)))
        XCTAssertFalse(frame.matches(WirelessFrame(pan: 193, tilt: -118, zoom: 1, format: "1080p", fps: 30)))
        for ticks in 1...2 {
            let zoom = 1 + Double(ticks) / PocketLens.unit
            XCTAssertEqual(frame.matches(WirelessFrame(pan: 193, tilt: -118, zoom: zoom, format: "4K", fps: 30)), ticks == 1)
        }
        let missing = WirelessFrame(pan: 193, tilt: -118, zoom: nil, format: "4K", fps: 30)
        XCTAssertFalse(frame.matches(missing))
        XCTAssertTrue(missing.matches(frame))
    }

    func testPlanUsesNativeSettingsInOrderAndSkipsUnchangedValues() throws {
        XCTAssertEqual(try manual.changes(from: automatic, fps: 30),
                       [.color(.dLogM), .manualExposure(true), .iso(100), .shutter(60),
                        .whiteBalance(kelvin: 4200), .channels(.mono), .micMuted(true), .micGain(1)])
        XCTAssertEqual(try automatic.changes(from: manual, fps: 30),
                       [.color(.normal), .manualExposure(false), .compensation(thirds: 2),
                        .automaticWhiteBalance, .channels(.stereo), .micGain(0), .micMuted(false)])
        XCTAssertTrue(try manual.changes(from: manual, fps: 30).isEmpty)
        XCTAssertTrue(try automatic.changes(from: automatic, fps: 30).isEmpty)
    }

    func testInvalidWritesAndMissingTransmitterFailInPreflight() throws {
        let channelsOnly = WirelessSettings(colour: automatic.colour, exposure: automatic.exposure, kelvin: nil,
                                            channels: automatic.channels, mic: nil)
        XCTAssertTrue(try channelsOnly.changes(from: automatic, fps: 30).isEmpty)
        XCTAssertThrowsError(try manual.changes(from: channelsOnly, fps: 30))
        for bad in [
            WirelessSettings(colour: 255, exposure: automatic.exposure, kelvin: nil, channels: 1, mic: nil),
            WirelessSettings(colour: 0, exposure: .manual(iso: 125, shutter: 60), kelvin: nil, channels: 1, mic: nil),
            WirelessSettings(colour: 0, exposure: .manual(iso: 100, shutter: 25), kelvin: nil, channels: 1, mic: nil),
            WirelessSettings(colour: 0, exposure: .auto(thirds: 10), kelvin: nil, channels: 1, mic: nil),
            WirelessSettings(colour: 0, exposure: automatic.exposure, kelvin: 4201, channels: 1, mic: nil),
            WirelessSettings(colour: 0, exposure: automatic.exposure, kelvin: nil, channels: 1, mic: .init(gain: 13, muted: false))
        ] {
            XCTAssertThrowsError(try bad.changes(from: automatic, fps: 30))
        }
    }

    @MainActor func testDisconnectedScenesHaveNoSideEffects() throws {
        let studio = Studio()
        let scenes = WirelessScenes()
        scenes.attach(studio)
        XCTAssertThrowsError(try scenes.command("save_wireless_scene", ["name":"desk"]))
        XCTAssertThrowsError(try scenes.command("recall_wireless_scene", ["id":UUID().uuidString]))
        XCTAssertThrowsError(try scenes.command("stop_wireless_scene", [:]))
        XCTAssertThrowsError(try scenes.setAutomatic(true))
        var state: Object = [:]
        scenes.addStatus(to: &state)
        XCTAssertEqual((state["wirelessScenes"] as? [Object])?.count, 0)
        XCTAssertEqual(state["wirelessCanSave"] as? Bool, false)
        XCTAssertEqual(state["wirelessSceneBusy"] as? Bool, false)
        XCTAssertEqual(state["wirelessAutoRestore"] as? Bool, false)
    }

    @MainActor func testQuiescentFeedbackThumbnailReconnectAndDelayedLens() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let studio = Studio(), scenes = WirelessScenes(folder: folder)
        scenes.attach(studio)
        let r = studio.receiver
        // Synthetic reports use the same fields as the measured compact attitude,
        // standalone video and lens replies. No socket or camera is opened.
        let name = "OsmoPocket3-UnitTest"
        var bytes = [UInt8](repeating: 0, count: 60)
        bytes[4] = 1; bytes[57] = 1
        let idle = try XCTUnwrap(PocketVideoStatus(push: bytes[...]))
        let attitude = try XCTUnwrap(WirelessPose(attitude: ([0x1d,0xf9,0,0,0x3d,1,128] + [UInt8](repeating: 0, count: 42))[...]))
        let format = try XCTUnwrap(PocketVideoFormat(reply: [0,16,3,0,0,4]))
        var lensBytes = [UInt8](repeating: 0, count: 47)
        lensBytes[10...15] = [217,0,178,1,217,0]
        let lens = try XCTUnwrap(PocketLens(lensBytes))
        var image: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 1280, 720, kCVPixelFormatType_32BGRA, nil, &image), kCVReturnSuccess)
        let buffer = try XCTUnwrap(image)
        studio.media.pipeline.publish(CIImage(color: .black).cropped(to: CGRect(x: 0,y: 0,width: 1280,height: 720)))

        func connect() async {
            let ready = expectation(description: "One attitude event settles without another changed pose")
            let token = scenes.$unavailable.filter { $0.isEmpty }.prefix(1).sink { _ in ready.fulfill() }
            r.handle(.connected(name))
            r.handle(.videoFormat(format)); r.handle(.videoStatus(idle))
            r.handle(.picture(buffer)); r.handle(.tracking(.idle)); r.handle(.attitude(attitude))
            await fulfillment(of: [ready], timeout: PocketLink.replyWindow)
            token.cancel()
        }
        r.handle(.lens(lens))
        await connect()
        XCTAssertTrue(scenes.canSave)
        XCTAssertFalse(scenes.canSaveSettings)
        _ = try scenes.command("save_wireless_scene", ["name":"  Desk  "])
        let first = try XCTUnwrap(scenes.scenes.first)
        XCTAssertEqual(first.name, "Desk")
        XCTAssertNotNil(NSImage(data: first.thumbnail))
        XCTAssertEqual(first.frame.zoom, 1)
        try scenes.setAutomatic(true)
        r.disconnectWiFi()
        XCTAssertTrue(scenes.scenes.isEmpty)

        await connect()
        XCTAssertEqual(scenes.scenes.first, first)
        XCTAssertTrue(scenes.automatic)
        XCTAssertFalse(scenes.status.hasPrefix("Confirmed"))
        let complete = expectation(description: "A delayed lens report confirms the unchanged pose")
        let token = scenes.$status.filter { $0.hasPrefix("Confirmed") }.prefix(1).sink { _ in complete.fulfill() }
        r.handle(.lens(lens))
        await fulfillment(of: [complete], timeout: PocketLink.replyWindow)
        token.cancel()
        XCTAssertFalse(scenes.busy)
        XCTAssertNoThrow(try scenes.apply(first))
        r.handle(.tracking(.locked(nil)))
        XCTAssertThrowsError(try scenes.apply(first))
        r.handle(.tracking(.idle))
        bytes[0] = 0x81
        r.handle(.videoStatus(PocketVideoStatus(push: bytes[...])))
        XCTAssertThrowsError(try scenes.apply(first))
        r.handle(.videoStatus(idle)); r.handle(.attitude(nil))
        XCTAssertThrowsError(try scenes.apply(first))
        r.disconnectWiFi()
        r.handle(.connected("OsmoPocket3-Other"))
        XCTAssertFalse(scenes.automatic)
        XCTAssertThrowsError(try scenes.apply(first))
    }
}
