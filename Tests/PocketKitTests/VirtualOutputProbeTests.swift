import CoreImage
import XCTest
import PocketKit
@testable import OpenPocket

final class VirtualOutputProbeTests: XCTestCase {
    // Opt in with an idle OBS sink. Never reads the Pocket or the desktop.
    func testSyntheticOutput() throws {
        guard ProcessInfo.processInfo.environment["OPENPOCKET_TEST_OBS"] == "1" else {
            throw XCTSkip("Set OPENPOCKET_TEST_OBS=1 to send synthetic video to OBS Virtual Camera.")
        }
        let output = try VirtualOutput(.obs)
        let context = CIContext()
        // Send each primary for a full camera reply window to let an independent
        // receiver identify the order and format without retaining any images.
        for color in [CIColor.red, .green, .blue] {
            let frame = CIImage(color:color).cropped(to:CGRect(origin:.zero,size:VirtualOutput.size))
            let start = ContinuousClock.now
            while start.duration(to:.now) < .seconds(PocketLink.replyWindow) {
                try output.send(frame,context:context)
                Thread.sleep(forTimeInterval:1.0/30)
            }
        }
    }
}
