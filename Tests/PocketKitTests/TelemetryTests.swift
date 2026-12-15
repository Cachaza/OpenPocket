import XCTest
import PocketKit

final class TelemetryTests: XCTestCase {
    // Independently calculated synthetic DUML v1 vectors, not captured camera traffic.
    func testReassemblyAndValidation() {
        let rec = Data([85,14,4,102,1,2,0,0,0,2,128,129,117,75])
        let transitioning = Data([85,14,4,102,1,2,0,0,0,2,128,193,113,9])
        let battery = Data([85,34,4,234,1,2,0,0,0,13,2] + Array(repeating: UInt8(0), count: 20) + [77,143,222])
        var decoder = TelemetryDecoder()
        var invalid = rec
        invalid[11] ^= 1
        XCTAssertEqual(decoder.receive(Data([0,85,0,0]) + invalid + rec.prefix(3)), [])
        XCTAssertEqual(decoder.receive(rec.dropFirst(3) + transitioning + battery), [.recording(true),.transition,.battery(77)])
    }
}

extension TelemetryTests {
    func testExtendedVideoStatusBounds() {
        var payload = [UInt8](repeating: 0, count: 58)
        payload[57] = 1; payload[6] = 1; payload[9] = 100; payload[18] = 2
        let info = CameraStorage(status: payload[...])
        XCTAssertEqual(info?.totalMiB,256)
        XCTAssertEqual(info?.freeMiB,100)
        XCTAssertEqual(info?.seconds,512)
        XCTAssertNil(CameraStorage(status:payload.dropLast()))
        payload[10] = 2
        XCTAssertNil(CameraStorage(status:payload[...]))
    }
}

extension TelemetryTests {
    func testNamedExposureTopic() throws {
        // Published 00/99 layout, synthetic ISO 2509 and 1/50 s, independent CRCs.
        let packet = Data([85, 72, 4, 87, 1, 2, 0, 0, 0, 0, 153, 2, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 46, 0, 14, 0, 99, 97, 109, 95, 101, 120, 112, 111, 95, 112, 97, 114, 97, 109, 0, 0, 0, 0, 0, 0, 22, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 205, 9, 0, 0, 50, 128, 165, 228])
        var decoder = TelemetryDecoder()
        let payload = Array(packet.dropFirst(11).dropLast(2))
        let reading = try XCTUnwrap(CameraExposure(topic: payload[...]))
        XCTAssertEqual(reading.iso, 2509)
        XCTAssertEqual(reading.shutterSeconds, 1.0 / 50)
        XCTAssertEqual(decoder.receive(packet), [.exposure(reading)])
        for end in 0..<payload.count { XCTAssertNil(CameraExposure(topic: payload[..<end])) }
        var wrong = payload
        wrong[15] = 0
        XCTAssertNil(CameraExposure(topic: wrong[...]))
        wrong = payload
        wrong[wrong.count-1] = 0
        XCTAssertEqual(CameraExposure(topic: wrong[...])?.shutterSeconds, 50)
    }
}
