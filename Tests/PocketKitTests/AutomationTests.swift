import XCTest
import AVFoundation
import CoreImage
import ImageIO
import PocketMCP
import PocketKit
@testable import OpenPocket

final class AutomationTests: XCTestCase {
    @MainActor func testFrameToolReturnsMCPImageAndMetadataOnlyOnRequest() throws {
        let studio = Studio()
        var session = ProtocolSession()
        func send(_ method: String, _ params: Object = [:]) throws -> Object {
            let request: Object = ["jsonrpc":"2.0", "id":1, "method":method, "params":params]
            let data = try JSONSerialization.data(withJSONObject: request)
            let response = session.receive(data, call: studio.performCommand)
            return try XCTUnwrap(response?["result"] as? Object)
        }
        _ = try send("initialize", ["protocolVersion":"2025-11-25"])
        let tools = try XCTUnwrap(try send("tools/list")["tools"] as? [Object])
        let frameTool = try XCTUnwrap(tools.first { $0["name"] as? String == "get_frame" })
        XCTAssertEqual((frameTool["annotations"] as? Object)?["readOnlyHint"] as? Bool, true)
        let call: Object = ["name":"get_frame"]
        studio.live = true
        let image = CIImage(color:.gray).cropped(to:CGRect(x:0,y:0,width:3840,height:2160))
        let look = Look(mirror:true, turns:1)
        studio.shareMCPFrames = false
        studio.media.pipeline.publish(look.preview(image), look:look)
        XCTAssertEqual(try send("tools/call", call)["isError"] as? Bool,true)
        XCTAssertThrowsError(try Tool.validate("get_frame",["path":"/tmp/test.jpg"]))
        XCTAssertTrue(studio.activity.isEmpty)
        studio.shareMCPFrames = true
        studio.media.pipeline.publish(look.preview(image), look:look)
        let response = try send("tools/call", call)
        let content = try XCTUnwrap(response["content"] as? [Object])
        XCTAssertEqual(content.compactMap { $0["type"] as? String }, ["image","text"])
        XCTAssertEqual(content.first?["mimeType"] as? String,"image/jpeg")
        let encoded = try XCTUnwrap(content.first?["data"] as? String)
        let data = try XCTUnwrap(Data(base64Encoded:encoded))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData,nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?,"public.jpeg")
        let decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source,0,nil))
        XCTAssertEqual(decoded.width,720)
        XCTAssertEqual(decoded.height,1280)
        let text = try XCTUnwrap(content.last?["text"] as? String)
        let info = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? Object)
        XCTAssertNil(info["jpeg"])
        XCTAssertEqual(info["rotation"] as? Int,90)
        XCTAssertEqual(info["mirror"] as? Bool,true)
        XCTAssertEqual(info["source"] as? String,"usb")
        XCTAssertEqual(info["width"] as? Int,decoded.width)
        XCTAssertEqual(info["height"] as? Int,decoded.height)
        let status = try send("tools/call",["name":"status"])
        XCTAssertEqual((status["content"] as? [Object])?.compactMap { $0["type"] as? String },["text"])
        XCTAssertEqual(studio.activity.count,1)
        XCTAssertFalse(studio.recording)
    }

    @MainActor func testWirelessFrameRejectsStaleClearedAndMismatchedSources() throws {
        let studio = Studio()
        studio.shareMCPFrames = true
        let pipeline = studio.media.pipeline
        let image = CIImage(color:.black).cropped(to:CGRect(x:0,y:0,width:1280,height:720))
        func frame() throws -> Object { try studio.performCommand("get_frame",[:]) }
        pipeline.publish(image,source:.wifi)
        XCTAssertThrowsError(try frame())
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil,1280,720,kCVPixelFormatType_32BGRA,nil,&buffer),kCVReturnSuccess)
        studio.receiver.handle(.connected("Pocket test"))
        studio.receiver.handle(.picture(try XCTUnwrap(buffer)))
        pipeline.publish(image,source:.usb)
        XCTAssertThrowsError(try frame())
        pipeline.publish(image,source:.wifi,at:.now - .seconds(WirelessPose.freshness))
        XCTAssertThrowsError(try frame())
        pipeline.publish(image,source:.wifi)
        let info = try studio.performCommand("get_capabilities",[:])
        XCTAssertEqual(info["frameReady"] as? Bool,true)
        let first = try frame()
        XCTAssertEqual(first["source"] as? String,"wifi")
        pipeline.publish(image,source:.wifi)
        let next = try frame()
        XCTAssertNotEqual(first["frameID"] as? UInt64, next["frameID"] as? UInt64)
        pipeline.publish(nil)
        XCTAssertThrowsError(try frame())
        XCTAssertEqual(try studio.performCommand("get_diagnostics",[:])["frameReady"] as? Bool,false)
    }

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
