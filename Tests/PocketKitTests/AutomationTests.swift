import XCTest
import AVFoundation
import PocketMCP
import PocketKit
@testable import OpenPocket

final class AutomationTests: XCTestCase {
    func testJSONRPCNegotiationAndNotifications() throws {
        var session = ProtocolSession()
        var calls = 0
        func send(_ method: String, _ params: Object, notified: Bool = false) -> Object? {
            var request: Object = ["jsonrpc":"2.0","method":method,"params":params]
            if !notified { request["id"] = "id" }
            let data = try! JSONSerialization.data(withJSONObject: request)
            return session.receive(data) { name, args in calls += 1; return ["action":name] }
        }
        XCTAssertNotNil(send("tools/list",[:])?["error"])
        let initResponse = try XCTUnwrap(send("initialize",["protocolVersion":"2025-11-25"])?["result"] as? Object)
        XCTAssertEqual(initResponse["protocolVersion"] as? String, "2025-11-25")
        XCTAssertNil(send("notifications/initialized",[:],notified:true))
        let list = try XCTUnwrap(send("tools/list",[:])?["result"] as? Object)
        XCTAssertEqual((list["tools"] as? [Object])?.count,Tool.catalog.count)
        XCTAssertNil(send("tools/call",["name":"record","arguments":["action":"start"]],notified:true))
        XCTAssertEqual(calls,0)
        let result = try XCTUnwrap(send("tools/call",["name":"status"])?["result"] as? Object)
        XCTAssertEqual(result["isError"] as? Bool,false)
        XCTAssertEqual(calls,1)
        XCTAssertNotNil(send("bad",[:])?["error"])
    }

    func testToolValidation() {
        for args: Object in [[:],["tilt":false],["x":1],["zoom":1.5],["pan":"12"]] {
            XCTAssertThrowsError(try Tool.validate("aim",args))
        }
        XCTAssertThrowsError(try Tool.validate("preview",["rotation":45]))
        XCTAssertThrowsError(try Tool.validate("preview",["mirror":1]))
        XCTAssertThrowsError(try Tool.validate("look",["exposure":Double.infinity]))
        XCTAssertThrowsError(try Tool.validate("keyframes",["ids":[],"secondsPerLeg":1]))
        XCTAssertThrowsError(try Tool.validate("record",["action":"delete"]))
        XCTAssertNoThrow(try Tool.validate("aim",["pan":-3600]))
        XCTAssertNoThrow(try Tool.validate("preview",["rotation":270,"mirror":true]))
    }

    @MainActor func testSharedStateAndAtomicChanges() throws {
        let studio = Studio()
        let r = try studio.performCommand("look", ["temperature":4000,"exposure":1,"bake":true])
        XCTAssertTrue(studio.look.bake)
        XCTAssertEqual(studio.look.temperature,4000)
        XCTAssertEqual((r["look"] as? Object)?["exposure"] as? Double,1)
        XCTAssertEqual(studio.remoteChange?.pane,.look)
        XCTAssertThrowsError(try studio.performCommand("look",["exposure":0,"temperature":1999]))
        XCTAssertEqual(studio.look.exposure,1)
        XCTAssertThrowsError(try studio.performCommand("record",["action":"start"]))
        XCTAssertThrowsError(try studio.performCommand("save_position",["name":"Test"]))
        XCTAssertThrowsError(try studio.performCommand("aim",["zoom":100]))
        _ = try studio.performCommand("transition",["seconds":2])
        XCTAssertEqual(studio.rig.transitionSeconds,2)
        XCTAssertEqual(studio.remoteChange?.pane,.frame)
        studio.busy = true
        XCTAssertThrowsError(try studio.performCommand("codec",["value":"ProRes 422"]))
        XCTAssertThrowsError(try studio.performCommand("look",["bake":false]))
        XCTAssertThrowsError(try studio.performCommand("record",["action":"resume"]))
    }

    func testEstimateWaitsForGrowthAndIgnoresBufferedIntervals() {
        var disk = DiskEstimate()
        XCTAssertNil(disk.observe(free:1000,bytes:100,duration:1))
        XCTAssertNil(disk.observe(free:1000,bytes:100,duration:2))
        XCTAssertEqual(disk.observe(free:1000,bytes:300,duration:3),10)
        XCTAssertEqual(disk.observe(free:1000,bytes:300,duration:4),10)
        XCTAssertEqual(disk.observe(free:500,bytes:500,duration:5),5)
        XCTAssertNil(disk.observe(free:500,bytes:0,duration:6))
    }

    func testGestureRequiresIntentAndRelease() {
        var gate = GestureGate()
        let half = GestureGate.hold / 2
        XCTAssertNil(gate.receive(.start, at:0))
        XCTAssertNil(gate.receive(.start, at:half))
        XCTAssertNil(gate.receive(nil, at:half + half/2))
        XCTAssertNil(gate.receive(.start, at:half*2))
        XCTAssertEqual(gate.receive(.start, at:half*3),.start)
        XCTAssertNil(gate.receive(.start, at:half*4))
        XCTAssertNil(gate.receive(.stop, at:half*5))
        XCTAssertNil(gate.receive(nil, at:half*6))
        XCTAssertNil(gate.receive(.stop, at:half*7))
        XCTAssertNil(gate.receive(.stop, at:half*8))
        XCTAssertEqual(gate.receive(.stop, at:half*9),.stop)
        XCTAssertNil(gate.receive(.start, at:half*20))
    }

    func testClippingAndPeakingPreserveMonitorGeometry() throws {
        let pipeline = ImagePipeline()
        let extent = CGRect(x:0,y:0,width:1920,height:1080)
        let image = CIImage(color:.gray).cropped(to:extent)
        XCTAssertEqual(ImagePipeline.focusEdges(image).extent,extent)
        if pipeline.device.supportsDynamicLibraries {
            let kernel = try XCTUnwrap(pipeline.clipping)
            let result = try XCTUnwrap(kernel.apply(extent:extent,arguments:[image]))
            XCTAssertEqual(result.extent,extent)
        }
    }
}

extension AutomationTests {
    func testLiveFileSizeDoesNotReuseURLCache() throws {
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data([1]).write(to: url)
        XCTAssertEqual(DiskEstimate.measure(url)?.bytes,1)
        let handle = try FileHandle(forWritingTo:url)
        try handle.seekToEnd()
        try handle.write(contentsOf:Data([2,3]))
        XCTAssertEqual(DiskEstimate.measure(url)?.bytes,3)
        try handle.close()
    }
}
