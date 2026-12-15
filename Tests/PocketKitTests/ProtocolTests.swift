import XCTest
import PocketKit

final class ProtocolTests: XCTestCase {
    let pose = Pose(pan: 33480, tilt: -315360, zoom: 100)
    static func fixtureLimits() throws -> Limits {
        try Limits(min: Pose(pan: -126000, tilt: -324000, zoom: 100), max: Pose(pan: 774000, tilt: 324000, zoom: 400),
                   step: Pose(pan: 3600, tilt: 3600, zoom: 1), home: Pose(pan: 0, tilt: 0, zoom: 100))
    }
    func testWireValuesFromDevice() throws {
        let wire: [UInt8] = [0xc8,0x82,0,0,0x20,0x30,0xfb,0xff]
        XCTAssertEqual(try UVC.encodePT(pose), wire)
        XCTAssertEqual(try UVC.decode(pt: wire, zoom: [100,0]), pose)
        XCTAssertEqual(try UVC.encodeZoom(400), [0x90,1])
        XCTAssertThrowsError(try UVC.encodeZoom(-1))
        XCTAssertThrowsError(try UVC.encodePT(Pose(pan: Int.max, tilt: 0, zoom: 100)))
        XCTAssertThrowsError(try UVC.decode(pt: Array(wire.dropLast()), zoom: [100,0]))
        XCTAssertThrowsError(try UVC.decode(pt: wire, zoom: [1]))
    }
    func testNudgeAndBoundaries() throws {
        let l = try Self.fixtureLimits()
        XCTAssertEqual(l.nudged(pose, horizontal: -1, vertical: 1), Pose(pan: 29880, tilt: -311760, zoom: 100))
        XCTAssertEqual(l.nudged(l.min, horizontal: -1, vertical: -1), l.min)
        XCTAssertEqual(l.nudged(l.max, horizontal: 1, vertical: 1), l.max)
        var bad = l.max; bad.zoom += 1
        XCTAssertThrowsError(try l.validate(bad))
        XCTAssertTrue(l.near(pose, Pose(pan: 33840, tilt: -315360, zoom: 100)))
        XCTAssertFalse(l.near(pose, Pose(pan: 34200, tilt: -315360, zoom: 100)))
        XCTAssertFalse(l.near(pose, l.nudged(pose, horizontal: 1, vertical: 0)))
    }
    func testRestartAndIdentity() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let l = try Self.fixtureLimits()
        var book = ShotBook(identity: "a", limits: l)
        book.last = pose
        book.shots = [Shot(name: "Desk", pose: pose, thumbnail: Data([1]))]
        XCTAssertNil(book.automaticTarget(for: "a", ranges: l))
        book.automatic = true
        try book.save(at: url)
        let reopened = try ShotBook.load(at: url, identity: "a", limits: l)
        XCTAssertEqual(book, reopened)
        XCTAssertEqual(reopened.automaticTarget(for: "a", ranges: l), pose)
        XCTAssertNil(reopened.automaticTarget(for: "b", ranges: l))
        XCTAssertNil(reopened.automaticTarget(for: nil, ranges: l))
        XCTAssertThrowsError(try ShotBook.load(at: url, identity: "b", limits: l))
        try Data("invalid".utf8).write(to: url)
        XCTAssertThrowsError(try ShotBook.load(at: url, identity: "a", limits: l))
    }
    func testMotion() throws {
        let l = try Self.fixtureLimits()
        let m = try Motion(frames: [l.min,pose,l.max], secondsPerLeg: 1)
        XCTAssertEqual(m.position(at: -1), l.min)
        XCTAssertEqual(m.position(at: 1), pose)
        XCTAssertEqual(m.position(at: 2), l.max)
        XCTAssertTrue(l.contains(m.position(at: 1.5)))
        XCTAssertThrowsError(try Motion(frames: [pose], secondsPerLeg: 1))
        XCTAssertThrowsError(try Motion(frames: [l.min,l.max], secondsPerLeg: 0))
    }
    func testCube() throws {
        let identity = "LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1"
        let cube = try Cube(text: identity, supported: 2...2)
        XCTAssertEqual(cube.rgba.count, 8 * 4 * MemoryLayout<Float>.size)
        for bad in ["LUT_3D_SIZE 3", "DOMAIN_MAX 2 1 1\n" + identity, identity + "\n1 1 1", "LUT_1D_SIZE 2", identity.replacingOccurrences(of: "1 1 1",with:"nan 1 1")] {
            XCTAssertThrowsError(try Cube(text: bad, supported: 2...2))
        }
    }
}
