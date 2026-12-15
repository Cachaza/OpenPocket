import XCTest
@testable import PocketKit
@testable import OpenPocket
import PocketMCP

final class StandaloneTests: XCTestCase {
    // Measured Pocket 3 fields, independent of the USB camera and Mac writer.
    func testStatusGuardsAndElapsedWidth() throws {
        var b = [UInt8](repeating: 0, count: 60)
        b[4] = 1; b[57] = 1; b[5] = 100; b[9] = 90; b[17] = 2
        b[29] = 2; b[32] = 2
        func read() throws -> PocketVideoStatus { try XCTUnwrap(PocketVideoStatus(push: b[...])) }
        XCTAssertEqual(try read().elapsed, 2)
        XCTAssertTrue(try read().canStart)
        for (byte, state): (UInt8,PocketVideoStatus.State) in [(0x41,.starting),(0x81,.recording),(0xc1,.stopping)] {
            b[0] = byte
            XCTAssertEqual(try read().state, state)
            XCTAssertFalse(try read().canStart)
            XCTAssertEqual(try read().canStop, state == .recording)
        }
        b[0] = 1; b[2] = 8
        XCTAssertFalse(try read().canStart)
        b[2] = 0; b[3] = 64
        XCTAssertFalse(try read().isVideo)
        b[3] = 0; b[57] = 35 // Webcam
        XCTAssertFalse(try read().canStart)
        b[57] = 1; b[17] = 0
        XCTAssertFalse(try read().canStart)
        b[5] = 0
        XCTAssertNil(try read().storage)
        XCTAssertNil(PocketVideoStatus(push: b.prefix(57)))
    }

    func testVideoFormatAndColor() throws {
        let format = try XCTUnwrap(PocketVideoFormat(reply: [0,16,3,0,0,4]))
        XCTAssertEqual(format.name, "4K")
        XCTAssertEqual(format.fps, 30)
        XCTAssertNil(PocketVideoFormat(reply: [0,16,0,0,0,4]))
        XCTAssertNil(PocketVideoFormat(reply: [0xe1]))
        let value = CameraSetting.color(.dLogM)
        XCTAssertEqual(value.command, 0x42)
        XCTAssertEqual(value.query, 0x43)
        XCTAssertEqual(try value.payload(current: nil), [0x3d])
        XCTAssertEqual(try CameraSetting.color(.normal).payload(current: nil), [0])
        XCTAssertNil(PocketColor(rawValue: 0xff))
    }

    func testPictureFragmentsResyncAndWrap() {
        let prefix = [UInt8](repeating: 0, count: 12)
        let first = prefix + [0,0,1,255,5,0,0,0,0x90,0,0,0,0,0,0,0,0,0]
        let end = prefix + [0,1,0x65]
        var assembler = PictureAssembler()
        XCTAssertNil(assembler.receive(first, sequence: 0))
        XCTAssertNil(assembler.receive(end, sequence: 16)) // loss
        XCTAssertNil(assembler.receive(first, sequence: 24))
        XCTAssertNil(assembler.receive(end+[0], sequence: 32)) // oversize
        XCTAssertNil(assembler.receive(first, sequence: 65528))
        XCTAssertEqual(assembler.receive(end, sequence: 0), [0,0,0,1,0x65])
        XCTAssertNil(assembler.receive(end, sequence: 0))
        XCTAssertNil(assembler.receive(prefix+[0,0,1,255], sequence: 8))
    }

    func testSeparateParametersAndSliceLengths() {
        let config = AVCFrame([0,0,0,1,0x67,100,0,0,1,0x68,1])
        XCTAssertEqual(config.sps, [0x67,100])
        XCTAssertEqual(config.pps, [0x68,1])
        XCTAssertTrue(config.samples.isEmpty)
        let frame = AVCFrame([0,0,1,6,0xff,0,0,0,1,0x65,0,0,3,1,0,0,1,0x61,0xab])
        XCTAssertEqual(Array(frame.samples), [0,0,0,5,0x65,0,0,3,1,0,0,0,2,0x61,0xab])
        XCTAssertTrue(AVCFrame([0,0,1]).samples.isEmpty)
    }

    func testSingleClipListing() throws {
        let name = "DJI_20261215000000_0001_D"
        func fixture(_ path: String) -> [UInt8] {
            var b = [UInt8](repeating: 0, count: 26)
            b[0] = 1; b[12] = 42; b[24] = 3
            b += [25,6,26,UInt8(path.utf8.count+6),0,0,0,1] + path.utf8
            b += [0,13,UInt8(name.utf8.count+4)] + (name + ".MP4").utf8
            return b
        }
        let manifest = fixture("DCIM/DJI_001/" + name)
        let clip = try XCTUnwrap(PocketClip(manifest: manifest))
        XCTAssertEqual(clip.size,42)
        var large = manifest
        large[12] = 0
        let extra: [UInt8] = [0x14,0x37,0x0b,0xd6,0xc6,1,0,0,0,0x17,0,0x18]
        XCTAssertNil(PocketClip(manifest: large))
        XCTAssertNil(PocketClip(manifest: large + extra.dropLast()))
        XCTAssertEqual(PocketClip(manifest: large + extra)?.size, 7_630_883_639)
        XCTAssertNil(PocketClip(manifest: large + extra + extra))
        XCTAssertEqual(clip.name,name+".MP4")
        for end in 0..<manifest.count { XCTAssertNil(PocketClip(manifest: Array(manifest.prefix(end)))) }
        XCTAssertNil(PocketClip(manifest: fixture("DCIM/../"+name)))
        XCTAssertNil(PocketClip(manifest: fixture("DCIM/DJI_001/"+name+"X")))
        XCTAssertNil(PocketClip(manifest: fixture("DCIM/DJI_001/"+name+"?path=")))
        XCTAssertEqual(Array(PocketClip.request(counter: 0x1102)[4..<16]),[2,17,0,0,0,0,1,0,0,0,1,0])
    }

    @MainActor func testToolsCannotConfuseCardAndMac() throws {
        let studio = Studio()
        XCTAssertThrowsError(try studio.performCommand("sd_record", ["action":"start"]))
        XCTAssertThrowsError(try studio.performCommand("sd_record", ["action":"stop"]))
        XCTAssertThrowsError(try studio.performCommand("import_latest", [:]))
        XCTAssertThrowsError(try Tool.validate("sd_record", ["action":"delete"]))
        XCTAssertThrowsError(try Tool.validate("import_latest", ["path":"other"]))
        XCTAssertNoThrow(try Tool.validate("camera_setting", ["colorProfile":"D-Log M"]))
        XCTAssertThrowsError(try Tool.validate("camera_setting", ["colorProfile":"D-Log2"]))
        XCTAssertFalse(studio.recording)
        let state = try studio.performCommand("status", [:])
        XCTAssertNil(state["sdState"])
        XCTAssertEqual(state["sdCanStart"] as? Bool, false)
        XCTAssertEqual(state["wirelessPreview"] as? Bool, false)
    }
}
