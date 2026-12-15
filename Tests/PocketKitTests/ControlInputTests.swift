import AppKit
import XCTest
import PocketKit
@testable import OpenPocket

final class ControlInputTests: XCTestCase {
    func testFrameFacesSymbolIsAvailableOnMac() {
        XCTAssertNotNil(NSImage(systemSymbolName: StudioLayout.frameFacesSymbol, accessibilityDescription: nil))
    }

    func testRotatedAndMirroredGestures() {
        let right = CGSize(width: 1, height: 0)
        let expected = [CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: -1, y: 0), CGPoint(x: 0, y: -1)]
        for (turns, value) in expected.enumerated() {
            XCTAssertEqual(ControlInput.cameraDirection(right, turns: turns, mirrored: false), value)
            XCTAssertEqual(ControlInput.cameraDirection(right, turns: turns, mirrored: true), CGPoint(x: -value.x, y: -value.y))
        }
        XCTAssertEqual(ControlInput.cameraDirection(CGSize(width: 0, height: -1), turns: 0, mirrored: true), CGPoint(x: 0, y: 1))
    }

    func testGuideRectangleExcludesLetterboxAndPillarbox() {
        let size = CGSize(width: 1600, height: 900)
        XCTAssertEqual(ControlInput.fittedFrame(size: size, source: size, turns: 0), CGRect(origin: .zero, size: size))
        let vertical = ControlInput.fittedFrame(size: size, source: size, turns: 1)
        XCTAssertEqual(vertical.midX, 800)
        XCTAssertEqual(vertical.height, 900)
        XCTAssertEqual(vertical.width, 900 * 9 / 16)
        let wide = ControlInput.fittedFrame(size: CGSize(width: 1600, height: 1200), source: size, turns: 2)
        XCTAssertEqual(wide.minY, 150)
        XCTAssertEqual(wide.height, 900)
    }

    func testInspectorPlacementUsesActualImageSize() {
        let landscape = CGSize(width: 3840, height: 2160)
        // Dimensions observed in the tiled window and the app’s requested default.
        let tile = CGSize(width: 785, height: 1041)
        XCTAssertNotNil(StudioLayout.bottomHeight(in: tile, source: landscape, turns: 0, rail: true))
        XCTAssertNil(StudioLayout.bottomHeight(in: tile, source: landscape, turns: 1, rail: true))
        XCTAssertNil(StudioLayout.bottomHeight(in: CGSize(width: 1264, height: 714), source: landscape, turns: 0, rail: true))
    }

    func testStickSpeedAndRelease() {
        var input = StickInput()
        input.set(CGPoint(x: 0.5, y: 0))
        XCTAssertEqual(input.step().x, 0)
        XCTAssertEqual(input.step().x, 1)
        XCTAssertEqual(input.step().x, 0)
        input.set(.zero)
        XCTAssertFalse(input.active)
        XCTAssertEqual(input.step().x, 0)
        input.set(CGPoint(x: 0.5, y: 0))
        XCTAssertEqual(input.step().x, 0)
        input.set(CGPoint(x: -1, y: 0))
        XCTAssertEqual(input.step().x, -1)
        input.set(CGPoint(x: 2, y: -2))
        XCTAssertEqual(hypot(input.vector.x, input.vector.y), 1, accuracy: Double.ulpOfOne)
        XCTAssertEqual(input.step().y, 0)
        XCTAssertEqual(input.step().y, -1)
    }

    func testZoomStepsStayInDeviceRangeAndPreserveBothAxes() throws {
        let limits = try ProtocolTests.fixtureLimits()
        let p = Pose(pan: 33480, tilt: -315360, zoom: 100)
        XCTAssertEqual(ControlInput.zoom(p, by: -1, in: limits), p)
        XCTAssertEqual(ControlInput.zoom(p, by: 1, in: limits), Pose(pan: p.pan, tilt: p.tilt, zoom: 110))
        XCTAssertEqual(ControlInput.zoom(limits.max, by: 1, in: limits), limits.max)
    }

    @MainActor func testCountdownCancelsWithoutStartingWriter() async throws {
        let studio = Studio()
        studio.live = true
        studio.recordDelay = 1
        studio.record()
        XCTAssertEqual(studio.countdown, 1)
        XCTAssertTrue(studio.locked)
        XCTAssertFalse(studio.busy)
        studio.record()
        await Task.yield()
        XCTAssertEqual(studio.countdown, 0)
        XCTAssertFalse(studio.locked)
        XCTAssertFalse(studio.recording)
    }
}

extension ControlInputTests {
    @MainActor func testFixedStickTracksWindowPointsWithoutFeedbackOrDrift() {
        let u = StudioLayout.unit
        let stick = StickSurface(frame: CGRect(x: 0, y: 0, width: 4*u, height: 4*u))
        var sent: [CGPoint] = []
        var stops = 0
        stick.changed = { sent.append($0) }
        stick.ended = { stops += 1 }
        let start = CGPoint(x: u, y: u)
        stick.begin(at: start)
        stick.drag(to: CGPoint(x: u+1, y: u-1))
        XCTAssertTrue(sent.isEmpty)
        let half = CGPoint(x: u*2, y: u+1)
        stick.drag(to: half)
        stick.setFrameOrigin(CGPoint(x: u, y: 0))
        stick.drag(to: half)
        XCTAssertEqual(sent, [CGPoint(x: 0.25, y: 0)])
        stick.drag(to: CGPoint(x: u*4, y: u))
        XCTAssertEqual(sent.last, CGPoint(x: 1, y: 0))
        stick.drag(to: start)
        XCTAssertEqual(stops, 1)
        stick.drag(to: CGPoint(x: u, y: -u))
        XCTAssertEqual(sent.last, CGPoint(x: 0, y: -1))
        stick.enabled = false
        stick.drag(to: half)
        stick.cancel()
        XCTAssertEqual(stops, 2)
        XCTAssertEqual(stick.vector, .zero)
        XCTAssertEqual(sent.count, 3)
    }
}

extension ControlInputTests {
    func testFaceFramingUsesUnionOrLargestRectangle() {
        let a = CGRect(x: 0, y: 0, width: 0.25, height: 0.25)
        let b = CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        XCTAssertNil(ControlInput.subject([], group: true))
        XCTAssertEqual(ControlInput.subject([a,b], group: true), CGPoint(x: 0.5, y: 0.5))
        XCTAssertEqual(ControlInput.subject([a,b], group: false), CGPoint(x: 0.75, y: 0.75))
    }
}
