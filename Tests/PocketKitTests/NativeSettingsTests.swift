import XCTest
@testable import PocketKit
@testable import OpenPocket
import PocketMCP

final class NativeSettingsTests: XCTestCase {
    // Measured replies with a directly paired transmitter in Webcam mode.
    let dsp: [UInt8] = [0,0xc0,4,0x1d,5,0,0,0,0,16,0,0,0,0,1,1,1,50,0x90,0,0,0,0,0x90,0,0,0,0]

    func testReadModifyWritePreservesOtherFields() throws {
        let block = try XCTUnwrap(PocketAudioBlock(reply: dsp))
        XCTAssertEqual(block.state, PocketMicState(muted: false, gain: 0))
        var muted = Array(dsp.dropFirst())
        muted[17] = 0x92
        XCTAssertEqual(try block.patched(.micMuted(true)), muted)
        let next = try XCTUnwrap(PocketAudioBlock(reply: [0] + muted))
        XCTAssertEqual(try next.patched(.micMuted(false)), Array(dsp.dropFirst()))
        for value in [-12,-1,0,1,12] {
            var expected = muted
            expected[19] = UInt8(bitPattern: Int8(value))
            XCTAssertEqual(try next.patched(.micGain(value)), expected)
            XCTAssertEqual(PocketAudioBlock(reply: [0]+expected)?.state, PocketMicState(muted: true, gain: value))
        }
        for value in [-13,13,Int.max] { XCTAssertThrowsError(try block.patched(.micGain(value))) }
        var unknown = dsp
        unknown[18] = 0xff
        for bad in [Array(dsp.dropLast()), unknown, dsp + [0], [0xe3]] { XCTAssertNil(PocketAudioBlock(reply: bad)) }
        XCTAssertThrowsError(try CameraSetting.micMuted(true).payload(current: nil))
    }

    func testMicReportNeverInfersMuteFromLevels() throws {
        let key = Array("cam_audio_status_v2".utf8)
        let header: [UInt8] = [2,6,0,0,0,0,0,0,0,0,0,143,0,19,0] + key + [0,0,0,0,0,0,114,0]
        var status = [UInt8](repeating: 0, count: 114)
        status[28] = 1
        status[27] = 10
        status[37] = 255
        XCTAssertEqual(PocketMicState(topic: (header+status)[...]), PocketMicState(muted: false, gain: -1))
        status[27] = 11
        status[3] = 53
        XCTAssertEqual(PocketMicState(topic: (header+status)[...])?.muted, true)
        status[28] = 0
        XCTAssertNil(PocketMicState(topic: (header+status)[...]))
        XCTAssertNil(PocketMicState(topic: (header+status).dropLast()))
        XCTAssertEqual(PocketChannels(reply: [0,0,1,32,0,1,2]), .stereo)
        XCTAssertNil(PocketChannels(reply: [0,0,1,32,0,1,3]))
        XCTAssertEqual(try CameraSetting.channels(.mono).payload(current: nil), [1,1,32,0,1,1])
    }

    func testExposureWireValues() throws {
        XCTAssertEqual(try CameraSetting.manualExposure(true).payload(current: nil), [4,0])
        XCTAssertEqual(try CameraSetting.manualExposure(false).payload(current: nil), [1,0])
        XCTAssertEqual(try CameraSetting.iso(50).payload(current: nil), [2])
        XCTAssertEqual(try CameraSetting.iso(100).payload(current: nil), [3])
        XCTAssertEqual(try CameraSetting.iso(6400).payload(current: nil), [9])
        XCTAssertEqual(try CameraSetting.shutter(60).payload(current: nil), [1,60,128,0,0,0,0])
        XCTAssertEqual(try CameraSetting.shutter(8000).payload(current: nil), [1,0x40,0x9f,0,0,0,0])
        XCTAssertThrowsError(try CameraSetting.iso(51).payload(current: nil))
        XCTAssertThrowsError(try CameraSetting.shutter(0).payload(current: nil))
    }

    @MainActor func testMCPAndUIShareMonitorState() throws {
        let studio = Studio()
        let response = try studio.performCommand("preview", ["histogram":true])
        XCTAssertTrue(studio.histogram)
        XCTAssertEqual(response["histogram"] as? Bool, true)
        XCTAssertThrowsError(try studio.performCommand("camera_setting", ["micMuted":true]))
        XCTAssertThrowsError(try studio.performCommand("dji_connection", ["action":"remember"]))
        XCTAssertThrowsError(try Tool.validate("dji_connection", ["action":"join","password":"unused"]))
        XCTAssertThrowsError(try Tool.validate("camera_setting", ["iso":100,"evThirds":1]))
        XCTAssertThrowsError(try Tool.validate("dji_tracking", ["action":"select","x":0.2]))
        XCTAssertNoThrow(try Tool.validate("dji_tracking", ["action":"select","x":0.1,"y":0.3,"width":0.25,"height":0.4]))
        XCTAssertNoThrow(try Tool.validate("camera_setting", ["micGainDB":-1]))
        XCTAssertNoThrow(try Tool.validate("look", ["radial":0.1, "reset":false]))
        XCTAssertNoThrow(try Tool.validate("microphone", ["monitor":false]))
        XCTAssertThrowsError(try Tool.validate("camera_setting", ["micMuted":1]))
    }
}
