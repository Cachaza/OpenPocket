import AppKit
import CoreImage
import Metal
import XCTest
import PocketKit
@testable import OpenPocket

final class MonitorTests: XCTestCase {
    func testAutoLogTransformRenderedOnlyOnceOnWirelessLogFrames() throws {
        // A 2³ inverse LUT maps black to white. A second pass maps it back to black.
        let invert = try Cube(text: "LUT_3D_SIZE 2\n1 1 1\n0 1 1\n1 0 1\n0 0 1\n1 1 0\n0 1 0\n1 0 0\n0 0 0", supported: 2...2)
        let bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        let black = CIImage(color: .black).cropped(to: bounds)
        let context = CIContext()
        func sample(_ image: CIImage) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &bytes, rowBytes: 4, bounds: bounds,
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            return bytes
        }
        let original = sample(black)
        let white = sample(CIImage(color: .white).cropped(to: bounds))
        var look = Look()
        for profile in [nil, PocketColor.normal, .hlg] {
            XCTAssertEqual(sample(look.wirelessPreview(black, color: profile, conversion: invert,
                                                        sameLUT: false, warp: nil).output), original)
        }
        XCTAssertEqual(sample(look.wirelessPreview(black, color: .dLogM, conversion: nil,
                                                    sameLUT: false, warp: nil).output), original)
        look.cube = invert
        let view = look.wirelessPreview(black, color: .dLogM, conversion: invert, sameLUT: true, warp: nil)
        XCTAssertEqual(sample(view.output), white)
        XCTAssertEqual(sample(view.base), white)
        look.compareOriginal = true
        XCTAssertEqual(sample(look.wirelessPreview(black, color: .dLogM, conversion: invert,
                                                    sameLUT: true, warp: nil).output), original)
    }

    func testGrabAnchorsSubjectAndTransformsScreenAxes() throws {
        let limits = try ProtocolTests.fixtureLimits()
        let center = CGPoint(x: 960, y: 540)
        func grab(turns: Int = 0, mirror: Bool = false, zoom: Int = 100) -> PreviewGrab {
            var p = limits.home
            p.zoom = zoom
            return PreviewGrab(pose: p, size: CGSize(width: 1920, height: 1080), turns: turns, mirror: mirror,
                               origin: center, limits: limits, reversePan: false, reverseTilt: false)
        }
        let right = CGPoint(x: 1200, y: 540)
        let down = CGPoint(x: 960, y: 780)
        let p = grab().destination(right)
        XCTAssertLessThan(p.pan, 0)
        XCTAssertEqual(p.tilt, 0)
        XCTAssertEqual(grab(mirror: true).destination(right).pan, -p.pan)
        XCTAssertGreaterThan(grab().destination(down).tilt, 0)
        XCTAssertLessThan(grab(turns: 1).destination(right).tilt, 0)
        XCTAssertEqual(grab(turns: 1).destination(right).pan, 0)
        XCTAssertGreaterThan(grab(zoom: 200).destination(right).pan, p.pan)
        XCTAssertEqual(grab().destination(CGPoint(x: 2000, y: 540)).pan, limits.min.pan)
        XCTAssertEqual(grab().destination(center), limits.home)
        XCTAssertEqual(grab().destination(right), p)
    }

    func testSelectionUsesCenterCoordinatesAndDistinctClearPacket() throws {
        // Fixed packets built independently from the normalized rectangle and DUML CRCs.
        let box = CGRect(x: 0.125, y: 0.25, width: 0.25, height: 0.5)
        let header: [UInt8] = [85,34,4,234,2,1,52,18,64,2,166]
        XCTAssertEqual(try TelemetryDecoder.trackingSelection(box, sequence: 0x1234),
                       Data(header + [1,0,0,52,18,0,0,128,62,0,0,0,63,0,0,128,62,0,0,0,63,104,145]))
        XCTAssertEqual(try TelemetryDecoder.trackingSelection(nil, sequence: 0x1234),
                       Data(header + Array(repeating: 0, count: 21) + [198,216]))
        XCTAssertThrowsError(try TelemetryDecoder.trackingSelection(box, sequence: 0))
        for bad in [CGRect.zero, .infinite, CGRect(x: 0, y: 0, width: 2, height: 1),
                    CGRect(x: 0.5, y: 0.5, width: -0.5, height: 0.25)] {
            XCTAssertThrowsError(try TelemetryDecoder.trackingSelection(bad, sequence: 1))
        }
    }

    func testCameraReportsWithIndependentChecksums() throws {
        // Synthetic center (.25,.5), width .25, height .5. CRCs computed independently.
        var packet = Data([85,36,4,64,1,2,1,0,0,2,137,0,0,0,0,0,160,65,0,0,128,62,0,0,0,63,0,0,128,62,0,0,0,63,111,219])
        let target = CGRect(x: 0.125,y: 0.25,width: 0.25,height: 0.5)
        var decoder = TelemetryDecoder()
        XCTAssertTrue(decoder.receive(packet.prefix(11)).isEmpty)
        XCTAssertEqual(decoder.receive(packet.dropFirst(11)), [.tracking(.locked(target))])
        packet[18] ^= 1
        XCTAssertTrue(decoder.receive(packet).isEmpty)
        XCTAssertEqual(TelemetryDecoder.trackingQuery, Data([85,14,4,102,2,1,1,0,64,2,165,0,93,179]))
        XCTAssertEqual(CameraTracking(reply: [0,1,0,0]), .locked(nil))
        XCTAssertEqual(CameraTracking(reply: [0,0,0,0]), .idle)
        XCTAssertNil(CameraTracking(reply: [1,1,0,0]))
        var push = Array(packet[11..<34])
        push.replaceSubrange(7..<11, with: [0,0,192,127]) // NaN
        XCTAssertNil(CameraTracking(push: push[...]))
        XCTAssertNil(CameraTracking(push: push.dropLast()))
        XCTAssertEqual(ControlInput.displayBox(target, turns: 0, mirrored: true).minX, 0.625)
        XCTAssertEqual(ControlInput.displayBox(target, turns: 1, mirrored: false),
                       CGRect(x: 0.25, y: 0.125, width: 0.5, height: 0.25))
    }

    @MainActor func testLockSurvivesExpiredCoordinateStream() async throws {
        let receiver = StatusReceiver(), rig = Rig()
        receiver.onTarget = { rig.leaveControlToCamera(true) }
        receiver.receivedTracking(.locked(CGRect(x: 0, y: 0, width: 1, height: 1)))
        XCTAssertEqual(receiver.trackingLabel, "locked")
        XCTAssertTrue(rig.cameraControl)
        XCTAssertFalse(rig.readyToSave)
        try await Task.sleep(for: .seconds(3.0/15)) // one update beyond the two-frame expiry
        XCTAssertNil(receiver.tracking)
        XCTAssertTrue(rig.cameraControl)
        receiver.receivedTracking(.idle)
        XCTAssertTrue(rig.cameraControl)
        receiver.stop()
        XCTAssertTrue(receiver.lastTrackingReport.isEmpty)
    }

    func testRenderedHistogramScalesRGBTogetherAndIgnoresAlpha() throws {
        // Equal red counts, twice as many per green bin, four times per blue.
        // Fixed-scale display used to bury all three in the bottom two rows.
        let ramp = (0...255).flatMap { x -> [UInt8] in [UInt8(x), UInt8(x/2), UInt8(x/4), 255] }
        let srgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let frame = CIImage(bitmapData: Data(ramp), bytesPerRow: ramp.count, size: CGSize(width: 256, height: 1),
                            format: .RGBA8, colorSpace: srgb)
        let plot = ImagePipeline.histogram(frame)
        let context = CIContext(mtlDevice: try XCTUnwrap(MTLCreateSystemDefaultDevice()))
        let height = Int(plot.extent.height)
        var bytes = [UInt8](repeating: 0, count: ramp.count * height)
        context.render(plot, toBitmap: &bytes, rowBytes: ramp.count, bounds: plot.extent, format: .RGBA8, colorSpace: srgb)
        func rows(_ x: Int, _ channel: Int) -> Int {
            (0..<height).filter { bytes[$0*ramp.count + x*4 + channel] > 0 }.count
        }
        XCTAssertEqual(rows(255, 0), height/4)
        XCTAssertEqual(rows(255, 1), 0)
        XCTAssertEqual(rows(0, 1), height/2)
        XCTAssertEqual(rows(0, 2), height)
        XCTAssertEqual(rows(128, 2), 0)
        XCTAssertEqual(bytes[255*4], 0) // dark above the red bar
        XCTAssertEqual(bytes[bytes.count-4], 255)
    }

    func testHistogramInMonitorValuesAndPresetOutput() throws {
        let context = CIContext(mtlDevice: try XCTUnwrap(MTLCreateSystemDefaultDevice()))
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        func pixel(_ colors: [UInt8]) -> CIImage {
            CIImage(bitmapData: Data(colors + [255]), bytesPerRow: 4, size: CGSize(width: 1,height: 1), format: .RGBA8, colorSpace: space)
        }
        for values: [UInt8] in [[0,64,128],[128,192,255]] {
            let bins = ImagePipeline.histogramBins(pixel(values))
            var h = [Float](repeating: 0, count: 256*4)
            context.render(bins, toBitmap: &h, rowBytes: h.count*MemoryLayout<Float>.size, bounds: bins.extent, format: .RGBAf, colorSpace: nil)
            for channel in values.indices {
                XCTAssertEqual((0..<256).filter { h[$0*4+channel] > 0 }, [Int(values[channel])])
            }
        }
        let neutral = pixel([128,128,128])
        for style in FilmStyle.allCases {
            let output = Look(style: style).apply(neutral, warp: nil)
            XCTAssertEqual(output.extent, neutral.extent)
            var rgba = [UInt8](repeating: 0, count: 4)
            context.render(output, toBitmap: &rgba, rowBytes: 4, bounds: output.extent, format: .RGBA8, colorSpace: space)
            XCTAssertEqual(rgba[3], 255)
            if style == .warm { XCTAssertGreaterThan(rgba[0], rgba[2]) }
            if style == .cool { XCTAssertLessThan(rgba[0], rgba[2]) }
        }
    }

    func testProfileLibraryCopiesValidatesAndRenames() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = ProfileLibrary(directory: directory.appendingPathComponent("Library"))
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertTrue(try library.files().isEmpty)
        let source = directory.appendingPathComponent("test.cube")
        let identity = "LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n"
        try identity.write(to: source, atomically: true, encoding: .utf8)
        let file = try library.add(source, hald: false)
        XCTAssertThrowsError(try library.add(source, hald: false))
        XCTAssertThrowsError(try library.rename(file, to: "../replace"))
        let renamed = try library.rename(file, to: "Custom")
        XCTAssertEqual(try library.files().map { $0.resolvingSymlinksInPath() }, [renamed.resolvingSymlinksInPath()])
        XCTAssertEqual(try ProfileLibrary.decode(renamed).dimension, 2)
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), identity)
    }

    func testHaldPNGUsesRedFastestLinearOrder() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".hald.png")
        defer { try? FileManager.default.removeItem(at: url) }
        // Level 2 Hald has an 8 × 8 raster holding a 4³ cube.
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 8*4, bitsPerPixel: 32))
        let bytes = try XCTUnwrap(bitmap.bitmapData)
        for i in 0..<64 {
            for c in 0..<3 { bytes[i*4+c] = UInt8((i >> (2*c)) % 4) * 85 }
            bytes[i*4+3] = 255
        }
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
        let cube = try ProfileLibrary.decode(url)
        XCTAssertEqual(cube.dimension, 4)
        cube.rgba.withUnsafeBytes { raw in
            let values = raw.bindMemory(to: Float.self)
            for i in 0..<64*4 { XCTAssertEqual(values[i], Float(bytes[i])/255, accuracy: 1.0/255) }
        }
    }
}
