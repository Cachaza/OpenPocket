import XCTest
@testable import PocketKit
@testable import OpenPocket
import PocketMCP

final class StudioLaunchTests: XCTestCase {
    func testLensReadbackBoundsAndFocus() throws {
        // Observed 47-byte report, 217...434 at landscape UHD.
        var b = [UInt8](repeating: 0, count: 47)
        b[10] = 217; b[12] = 178; b[13] = 1; b[14] = 217
        let lens = try XCTUnwrap(PocketLens(b))
        XCTAssertEqual(lens.range, 1...2)
        XCTAssertEqual(try lens.target(1.1), [10,78,239,0])
        XCTAssertEqual(try lens.target(2), [10,78,178,1])
        for bad in [0,2.1,Double.nan,Double.infinity] { XCTAssertThrowsError(try lens.target(bad)) }
        b[14] = 0
        XCTAssertNil(PocketLens(b)); XCTAssertNil(PocketLens([]))
        XCTAssertEqual(try PocketLens.focus(CGPoint(x:0.5,y:0.5)), [0,0,0,63,0,0,0,63] + Array(repeating:0,count:13))
        XCTAssertThrowsError(try PocketLens.focus(CGPoint(x:-1,y:0)))
        for turns in 0..<4 {
            for mirror in [false,true] {
                let box = CGRect(x:0.25,y:0.125,width:0.25,height:0.5)
                let mapped = ControlInput.displayBox(box, turns:turns, mirrored:mirror)
                let tap = CGPoint(x:mapped.midX * 720,y:mapped.midY * 1280)
                XCTAssertEqual(ControlInput.cameraPoint(tap, size:CGSize(width:720,height:1280), turns:turns, mirrored:mirror),
                               CGPoint(x:box.midX,y:box.midY))
            }
        }
    }

    func testMeterValidatesLayoutWithoutInventingAudio() throws {
        var b: [UInt8] = [0,0,0,51,0,3,0,51,0,10,0,100,0,100] + Array(repeating:0,count:100)
        let meter = try XCTUnwrap(PocketMeter(b))
        XCTAssertEqual(meter.level,51); XCTAssertEqual(meter.scale,100)
        b[3] = 101; XCTAssertNil(PocketMeter(b))
        b[3] = 0; b[11] = 0; XCTAssertNil(PocketMeter(b))
        XCTAssertNil(PocketMeter([]))
    }

    func testTakeImportIsOneShotAndRequiresArmingAndCleanStop() {
        var b = [UInt8](repeating:0,count:60); b[4] = 1; b[57] = 1
        let idle = PocketVideoStatus(push:b[...])
        b[2] = 8; let writing = PocketVideoStatus(push:b[...])
        b[0] = 0x81; b[29] = 4
        let recording = PocketVideoStatus(push:b[...])
        var take = TakeImport()
        XCTAssertFalse(take.receive(recording,enabled:true))
        XCTAssertFalse(take.receive(idle,enabled:true))
        take.arm(enabled:true)
        XCTAssertFalse(take.receive(recording,enabled:true))
        XCTAssertFalse(take.receive(writing,enabled:true))
        XCTAssertTrue(take.receive(idle,enabled:true))
        XCTAssertEqual(take.recordedSeconds,4)
        XCTAssertFalse(take.receive(idle,enabled:true))
        take.arm(enabled:true)
        XCTAssertFalse(take.receive(recording,enabled:true))
        XCTAssertFalse(take.receive(nil,enabled:true))
        XCTAssertFalse(take.receive(idle,enabled:true))
        take.arm(enabled:true); take.disarmUnconfirmed()
        XCTAssertFalse(take.receive(recording,enabled:true)); XCTAssertFalse(take.receive(idle,enabled:true))
    }

    func testTakeRetainsBriefMuteUntilNextRecording() {
        var b = [UInt8](repeating: 0, count: 60)
        b[4] = 1; b[57] = 1
        let idle = PocketVideoStatus(push: b[...])
        var check = TakeAudioCheck()
        check.receive(idle, muted: true)
        XCTAssertNil(check.firstMute)
        b[0] = 0x81; b[29] = 98; b[30] = 1 // second 354 in the sustained test
        let recording = PocketVideoStatus(push: b[...])
        check.receive(recording, muted: nil)
        XCTAssertNil(check.firstMute)
        check.receive(recording, muted: true)
        check.receive(recording, muted: false)
        check.receive(nil, muted: nil)
        b[29] += 1
        check.receive(PocketVideoStatus(push: b[...]), muted: true)
        check.receive(idle, muted: false)
        XCTAssertEqual(check.firstMute, 354)
        check.receive(recording, muted: false)
        XCTAssertNil(check.firstMute)
    }

    func testSDTransferUsesWholeLength() throws {
        let rollover = Int64(UInt32.max)+1
        XCTAssertEqual(try PocketClip.transferSize(listed:42,total:42),42)
        XCTAssertEqual(try PocketClip.transferSize(listed:2*rollover+42,total:2*rollover+42),2*rollover+42)
        XCTAssertThrowsError(try PocketClip.transferSize(listed:42,total:2*rollover+42))
        XCTAssertThrowsError(try PocketClip.transferSize(listed:42,total:rollover+43))
        XCTAssertThrowsError(try PocketClip.transferSize(listed:0,total:0))
    }

    @MainActor func testAutofocusDiscoveryAndCommandValidation() throws {
        for mode in ["AF-S","AF-C"] {
            XCTAssertNoThrow(try Tool.validate("wireless_lens", ["focusMode":mode]))
        }
        for args: Object in [["focusMode":"manual"], ["focusMode":1], ["focusMode":"AF-S","zoom":1],
                             ["focusMode":"AF-C","x":0.5,"y":0.5]] {
            XCTAssertThrowsError(try Tool.validate("wireless_lens", args))
        }
        let studio = Studio(), receiver = studio.receiver
        XCTAssertThrowsError(try studio.performCommand("wireless_lens",["focusMode":"AF-C"]))
        receiver.handle(.connected("OsmoPocket3-Test"))
        var bytes = [UInt8](repeating: 0, count: 58)
        bytes[4] = 1; bytes[57] = 1
        receiver.handle(.videoStatus(try XCTUnwrap(PocketVideoStatus(push: bytes[...]))))
        receiver.handle(.tracking(.idle))
        XCTAssertFalse(receiver.focusModeReady)
        receiver.handle(.focusMode(.continuous))
        for name in ["status","get_camera_settings","get_capabilities","get_diagnostics"] {
            let s = try studio.performCommand(name,[:])
            XCTAssertEqual(s["focusMode"] as? String, "AF-C")
            XCTAssertEqual(s["focusModeAvailable"] as? Bool, true)
            XCTAssertEqual(s["focusModeReady"] as? Bool, true)
            XCTAssertEqual(s["focusModePending"] as? Bool, false)
            XCTAssertNil(s["requestedFocusMode"])
        }
        // Idempotent requests don't need a socket or another lens update.
        XCTAssertNoThrow(try studio.performCommand("wireless_lens",["focusMode":"AF-C"]))
        receiver.handle(.tracking(.locked(nil)))
        XCTAssertFalse(receiver.focusModeReady)
        XCTAssertEqual(receiver.focusMode, .continuous)
        receiver.disconnectWiFi()
        let s = try studio.performCommand("get_camera_settings",[:])
        XCTAssertNil(s["focusMode"])
        XCTAssertEqual(s["focusModeAvailable"] as? Bool, false)
        XCTAssertEqual(s["focusModeReady"] as? Bool, false)
    }

    @MainActor func testDiscoveryAndConfiguration() throws {
        let path = URL(fileURLWithPath:"/Applications/My \"Studio\".app/Contents/MacOS/OpenPocketMCP")
        let config = try Discovery.configuration(helper:path)
        let decoded = try JSONSerialization.jsonObject(with: Data(config.utf8)) as? [String:[String:[String:String]]]
        XCTAssertEqual(decoded?["mcpServers"]?["openpocket"]?["command"],path.path)
        XCTAssertTrue(try Discovery.prompt(helper:path).contains(config))
        let studio = Studio()
        for name in Discovery.readers {
            if name == "get_frame" {
                XCTAssertThrowsError(try studio.performCommand(name,[:]), "No camera connected")
                continue
            }
            let response = try studio.performCommand(name,[:])
            XCTAssertTrue(JSONSerialization.isValidJSONObject(response))
        }
        let info = try studio.performCommand("get_capabilities",[:])
        XCTAssertEqual((info["tools"] as? [Object])?.count,Tool.catalog.count)
        XCTAssertEqual(info["mode"] as? String,"Disconnected")
        XCTAssertTrue(studio.activity.isEmpty)
        XCTAssertThrowsError(try studio.performCommand("wireless_restore",["enabled":true]))
        XCTAssertThrowsError(try studio.performCommand("monitor_dlog_m",["profile":"../outside.cube"]))
        XCTAssertThrowsError(try Tool.validate("monitor_dlog_m",["profile":"A","disable":true]))
        XCTAssertThrowsError(try Tool.validate("monitor_dlog_m",["disable":false]))
        XCTAssertNoThrow(try Tool.validate("monitor_dlog_m",["disable":true]))
        XCTAssertThrowsError(try Tool.validate("wireless_lens",["zoom":1,"x":1]))
        XCTAssertThrowsError(try Tool.validate("wireless_lens",["y":1]))
        XCTAssertThrowsError(try studio.performCommand("wireless_lens",["zoom":1.1]))
        XCTAssertThrowsError(try studio.performCommand("save_wireless_scene",["name":"Desk"]))
    }
}
