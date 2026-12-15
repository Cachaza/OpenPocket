import XCTest
@testable import PocketKit
@testable import OpenPocket
import PocketMCP

final class WirelessFramingTests: XCTestCase {
    // Measured Pocket 3 fields only. Other bytes are zeroed, including roll.
    private var report: [UInt8] { [0x1d,0xf9,0,0,0x3d,1,0x80] + [UInt8](repeating: 0, count: 42) }

    func testCompactFeedbackAndAbsoluteCommand() throws {
        let reading = try XCTUnwrap(WirelessPose(attitude: ([0]+report).dropFirst()))
        XCTAssertEqual(reading.pan, 317)
        XCTAssertEqual(reading.tilt, -37)
        XCTAssertTrue(reading.canAim)
        XCTAssertEqual(try reading.target(pan: 327, tilt: -37), [0x47,1,0,0,0x1d,0xf9,5,5])
        XCTAssertEqual(try reading.target(pan: 317, tilt: -27), [0x3d,1,0,0,0x13,0xf9,5,5])
    }

    func testUnknownModeLayoutAndReachFailClosed() throws {
        XCTAssertNil(WirelessPose(attitude: report.dropLast()))
        XCTAssertNil(WirelessPose(attitude: (report+[0])[...]))
        var bytes = report
        bytes[6] = 0
        let unknown = try XCTUnwrap(WirelessPose(attitude: bytes[...]))
        XCTAssertFalse(unknown.canAim)
        XCTAssertThrowsError(try unknown.target(pan: 317, tilt: -37))
        let reading = try XCTUnwrap(WirelessPose(attitude: report[...]))
        for (x,y) in [(-481,0),(581,0),(0,-441),(0,701),(Int.max,Int.min)] {
            XCTAssertThrowsError(try reading.target(pan: x, tilt: y))
        }
        bytes = report
        bytes[5] = 3
        XCTAssertFalse(try XCTUnwrap(WirelessPose(attitude: bytes[...])).canAim)
    }

    func testPitchContinuityAcrossNativeWrap() throws {
        var bytes = report
        // At native +179.9° and -179.9° the reported tilt differs by two tenths.
        bytes[0] = 7; bytes[1] = 7
        let above = try XCTUnwrap(WirelessPose(attitude: bytes[...]))
        XCTAssertEqual(above.tilt, 1)
        XCTAssertEqual(try above.target(pan: 317, tilt: -1)[4...5], [9,7])
        bytes[0] = 0xf9; bytes[1] = 0xf8
        let below = try XCTUnwrap(WirelessPose(attitude: bytes[...]))
        XCTAssertEqual(below.tilt, -1)
        XCTAssertEqual(try below.target(pan: 317, tilt: 1)[4...5], [0xf7,0xf8])
    }

    @MainActor func testWirelessToolCannotFallBackToUSBOrInventFeedback() throws {
        XCTAssertNoThrow(try Tool.validate("wireless_aim", ["panDegrees":31.7,"tiltDegrees":-3.7]))
        for args: Object in [[:],["pan":317],["tiltDegrees":false],["panDegrees":Double.infinity]] {
            XCTAssertThrowsError(try Tool.validate("wireless_aim", args))
        }
        let studio = Studio()
        XCTAssertThrowsError(try studio.performCommand("wireless_aim", ["panDegrees":31.7]))
        XCTAssertThrowsError(try studio.performCommand("dji_tracking", ["action":"center"]))
        XCTAssertNil(try studio.performCommand("status", [:])["wirelessPanDegrees"])
    }

    func testWirelessWindowAndGrabGeometry() throws {
        let source = CGSize(width: 1280, height: 720)
        let tile = CGSize(width: 785, height: 1041)
        XCTAssertNotNil(StudioLayout.bottomHeight(in: tile, source: source, turns: 0, rail: false, wireless: true))
        XCTAssertNil(StudioLayout.bottomHeight(in: tile, source: source, turns: 1, rail: false, wireless: true))
        let center = CGPoint(x: source.width/2, y: source.height/2)
        let right = CGPoint(x: source.width, y: center.y)
        let drag = ControlInput.grabAngles(from: center, to: right, size: source, turns: 0, mirror: false, zoom: 1)
        let mirrored = ControlInput.grabAngles(from: center, to: right, size: source, turns: 0, mirror: true, zoom: 1)
        XCTAssertLessThan(drag.x, 0)
        XCTAssertEqual(drag.x, -mirrored.x)
        XCTAssertEqual(drag.y, 0)
    }
}
