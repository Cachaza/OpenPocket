import CoreImage
import AVFoundation
import XCTest
import PocketMCP
@testable import PocketKit
@testable import OpenPocket

final class ProductionToolsTests: XCTestCase {
    let size = CGSize(width: 1280, height: 720)

    func testAutoCompositionUsesMeasuredSizeAndUpperThird() throws {
        let centered = ControlInput.centerTarget
        let plan = try AutoComposition(box: centered, size: size, turns: 0, zoom: 1, range: 1...2)
        XCTAssertEqual(plan.pan, 0)
        XCTAssertLessThan(plan.tilt, 0)
        XCTAssertEqual(plan.zoom, 1)
        let h = centered.height
        let framed = centered.offsetBy(dx:0, dy:(1+h/2)/3 - centered.midY)
        let result = try AutoComposition(box:framed,size:size,turns:0,zoom:1,range:1...2)
        XCTAssertEqual(result.tilt,0,accuracy:Double.ulpOfOne*size.height)
        let right = try AutoComposition(box:CGRect(x:0.7,y:0.4,width:0.1,height:0.1),size:size,turns:0,zoom:1,range:1...2)
        XCTAssertGreaterThan(right.pan,0)
        XCTAssertEqual(right.zoom,2)
        let rotated = try AutoComposition(box:centered,size:size,turns:1,zoom:1,range:1...2)
        XCTAssertNotEqual(rotated.pan,0)
        XCTAssertEqual(rotated.tilt,0)
        XCTAssertThrowsError(try AutoComposition(box:.zero,size:size,turns:0,zoom:1,range:1...2))
        let home = Pose(pan:0,tilt:0,zoom:100)
        let limits = try Limits(min:home,max:Pose(pan:0,tilt:0,zoom:200),step:Pose(pan:1,tilt:1,zoom:1),home:home)
        var notes = [String]()
        let bounded = try right.usbTarget(home,book:ShotBook(identity:nil,limits:limits),notes:&notes)
        XCTAssertEqual(bounded.pan,0)
        XCTAssertFalse(notes.isEmpty)
        // Live test at −88.8° requested −94.8°, USB minimum −90°.
        notes = []
        let tilt = AutoComposition.axis(from:-319680,by:-21600,step:3600,within:-324000...324000,
                                        name:"Tilt",units:3600,notes:&notes)
        XCTAssertEqual(tilt,-323280)
        XCTAssertTrue(notes[0].contains("-94.8"))
    }

    func testCalibrationRecoversShaderCoefficient() throws {
        let c = CGPoint(x:size.width/2,y:size.height/2)
        let line = [CGPoint(x:size.width/4,y:size.height/4), CGPoint(x:c.x,y:size.height/4),
                    CGPoint(x:size.width*3/4,y:size.height/4)]
        for k in [LensCalibration.limits.lowerBound/2,0,LensCalibration.limits.upperBound/2] {
            let samples = line.map { p -> CGPoint in
                let dx = p.x-c.x, dy = p.y-c.y
                let r2 = (dx*dx+dy*dy)/(c.x*c.x+c.y*c.y)
                let scale = (1+k*r2)/max(1,1+k)
                return CGPoint(x:c.x+dx*scale,y:c.y+dy*scale)
            }
            let fit = try LensCalibration.fit(samples,size:size)
            XCTAssertEqual(fit,k,accuracy:Double.ulpOfOne*size.width)
        }
        XCTAssertThrowsError(try LensCalibration.fit([],size:size))
        XCTAssertThrowsError(try LensCalibration.fit([.zero,c,CGPoint(x:c.x*1.5,y:c.y*1.5)],size:size))
        XCTAssertThrowsError(try LensCalibration.fit([line[0],line[2],line[1]],size:size))
    }

    func testAutomaticCalibrationOfChartAndAmbiguousScene() throws {
        let context = CIContext()
        let bounds = CGRect(origin:.zero,size:size)
        let black = CIImage(color:.black).cropped(to:bounds)
        let stripe = CIImage(color:.white).cropped(to:CGRect(x:0,y:0,width:size.width,height:size.height/4))
        let points = try LensCalibration.measure(stripe.composited(over:black),context:context)
        XCTAssertEqual(try LensCalibration.fit(points,size:size),0)
        XCTAssertThrowsError(try LensCalibration.measure(black,context:context))
        let band = stripe.transformed(by:.init(translationX:0,y:size.height/4))
        XCTAssertThrowsError(try LensCalibration.measure(band.composited(over:black),context:context))
    }

    func testChartRecoversCurvedEdgeWithinPixelPrecision() throws {
        let w = Int(size.width), h = Int(size.height)
        let cx = size.width/2, cy = size.height/2, lineY = size.height/4
        let k = LensCalibration.limits.lowerBound/2
        var raster = [UInt8](repeating:0, count:w*h)
        for x in w/4...w*3/4 {
            // Project the known straight edge using the forward shader equation.
            let px = CGFloat(x)+0.5
            var lo = 0.0, hi = size.width
            while lo.nextUp < hi {
                let mid = (lo+hi)/2
                let r2 = ((mid-cx)*(mid-cx)+(lineY-cy)*(lineY-cy))/(cx*cx+cy*cy)
                if cx+(mid-cx)*(1+k*r2) < px { lo = mid } else { hi = mid }
            }
            let r2 = ((hi-cx)*(hi-cx)+(lineY-cy)*(lineY-cy))/(cx*cx+cy*cy)
            let boundary = Int((cy+(lineY-cy)*(1+k*r2)).rounded())
            for y in 0..<boundary { raster[y*w+x] = .max }
        }
        let points = try LensCalibration.chart(raster,width:w,height:h)
        let fit = try LensCalibration.fit(points,size:size)
        XCTAssertLessThan(fit,0)
        for point in points {
            let corrected = try XCTUnwrap(LensCalibration.corrected(point,size:size,k:fit))
            XCTAssertEqual(corrected.y,lineY,accuracy:1)
        }
    }

    func testVirtualCameraPackagesPortraitWithBlackBars() throws {
        let frame = CIImage(color:.white).cropped(to:CGRect(x:0,y:0,width:size.height,height:size.width))
        let time = CMClockGetTime(CMClockGetHostTimeClock())
        let sample = try VirtualOutput.sample(frame, context: CIContext(), pool: VirtualOutput.makePool(), pts: time)
        let pixel = try XCTUnwrap(sample.imageBuffer)
        XCTAssertEqual(CVPixelBufferGetWidth(pixel),1920)
        XCTAssertEqual(CVPixelBufferGetHeight(pixel),1080)
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(pixel), kCVPixelFormatType_32BGRA)
        XCTAssertEqual(sample.duration,CMTime(value:1,timescale:30))
        XCTAssertEqual(sample.presentationTimeStamp,time)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(pixel,.readOnly),kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(pixel,.readOnly) }
        let line = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixel)).advanced(by: CVPixelBufferGetBytesPerRow(pixel)*540)
        XCTAssertEqual(line.load(as: UInt32.self),0xff000000)
        XCTAssertEqual(line.load(fromByteOffset: 960*4, as: UInt32.self),0xffffffff)
    }

    @MainActor func testToolsStayIdleWithoutVideoAndRequireSharingConsent() throws {
        let studio = Studio()
        for tool in ["virtual_camera","auto_frame","calibrate_lens"] {
            XCTAssertThrowsError(try Tool.validate(tool,["action":"unknown"]))
        }
        XCTAssertThrowsError(try studio.performCommand("auto_frame",["action":"start"]))
        XCTAssertThrowsError(try studio.performCommand("calibrate_lens",["action":"chart"]))
        XCTAssertThrowsError(try studio.performCommand("calibrate_lens",["action":"saved"]))
        XCTAssertThrowsError(try studio.performCommand("virtual_camera",["action":"start"]))
        studio.allowRemoteSharing = true
        XCTAssertThrowsError(try studio.performCommand("virtual_camera",["action":"start"]))
        let state = try studio.performCommand("get_capabilities",[:])
        for key in ["virtualSharing","autoFrameReady","autoFrameBusy","lensCalibrationAvailable"] {
            XCTAssertEqual(state[key] as? Bool,false)
        }
        XCTAssertNil(studio.autoFrameTask)
        XCTAssertFalse(studio.sharePending)
        XCTAssertEqual(studio.look.radial,0)
    }
}
