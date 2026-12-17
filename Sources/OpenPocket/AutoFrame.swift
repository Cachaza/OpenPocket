import Foundation
import PocketKit

/// One composition change from a DJI-reported box. No host face detector.
struct AutoComposition {
    let pan, tilt, zoom: Double

    init(box: CGRect, size: CGSize, turns: Int, zoom current: Double, range: ClosedRange<Double>) throws {
        guard size.width > 0, size.height > 0, current > 0, range.contains(current),
              box.width > 0, box.height > 0, CGRect(x: 0,y: 0,width: 1,height: 1).contains(box) else {
            throw PocketError("Wait for a complete Pocket target and zoom reading.")
        }
        let visible = ControlInput.displayBox(box, turns: turns, mirrored: false)
        // Match our measured talking-head box. Aim the upper third of the
        // subject at the upper thirds guide. Do not zoom past either frame edge.
        let ideal = ControlInput.centerTarget.height / visible.height
        let ratio = min(ideal, 1 / visible.width)
        zoom = min(range.upperBound, max(range.lowerBound, current * ratio))
        let height = visible.height * zoom / current
        let y = min(1 - height/2, max(height/2, (1 + height/2) / 3))
        let target = ControlInput.cameraPoint(CGPoint(x: 0.5,y: y), size: CGSize(width: 1,height: 1),
                                              turns: turns, mirrored: false)
        let center = CGPoint(x: size.width/2, y: size.height/2)
        func ray(_ x: CGFloat, _ y: CGFloat, _ z: Double) -> CGPoint {
            ControlInput.grabAngles(from: CGPoint(x: x*size.width, y: y*size.height), to: center,
                                    size: size, turns: 0, mirror: false, zoom: z)
        }
        let from = ray(box.midX,box.midY,current), to = ray(target.x,target.y,zoom)
        pan = (from.x - to.x) * 180 / .pi
        tilt = (from.y - to.y) * 180 / .pi
    }

    // Keep every axis within travel, on a whole step from the measured
    // starting point. Never send an unreachable pose to get more headroom.
    static func axis(from current: Int, by delta: Int, step: Int, within range: ClosedRange<Int>,
                     name: String, units: Int, notes: inout [String]) -> Int {
        let wanted = current + delta
        let bounded = min(range.upperBound, max(range.lowerBound, wanted))
        if wanted != bounded {
            let scale = Double(units)
            notes.append("\(name) requested \(Double(wanted)/scale)°, allowed \(Double(range.lowerBound)/scale)…\(Double(range.upperBound)/scale)°. Reposition the handle for more travel.")
        }
        return current + (bounded-current)/step*step
    }

    func usbTarget(_ pose: Pose, book: ShotBook, notes: inout [String]) throws -> Pose {
        let limits = book.limits
        try limits.validate(pose)
        func move(_ degrees: Double, step: Int, reverse: Bool) -> Int {
            Int((degrees * Double(Pose.unitsPerDegree) / Double(step)).rounded()) * step * (reverse ? -1 : 1)
        }
        let pan = Self.axis(from: pose.pan, by: move(self.pan,step:limits.step.pan,reverse:book.reversePan),
                            step: limits.step.pan, within: limits.min.pan...limits.max.pan, name:"Pan", units:Pose.unitsPerDegree, notes:&notes)
        let tilt = Self.axis(from: pose.tilt, by: move(self.tilt,step:limits.step.tilt,reverse:book.reverseTilt),
                             step: limits.step.tilt, within: limits.min.tilt...limits.max.tilt, name:"Tilt", units:Pose.unitsPerDegree, notes:&notes)
        let requestedZoom = Int((zoom * Double(limits.min.zoom)).rounded())
        // One advertised zoom step can return the unchanged value on Pocket 3.
        let z = abs(requestedZoom-pose.zoom) <= limits.step.zoom ? pose.zoom : requestedZoom
        let target = Pose(pan: pan, tilt: tilt, zoom: z)
        try limits.validate(target)
        return target
    }
}

extension Studio {
    var canAutoFrame: Bool {
        guard autoFrameTask == nil, !locked, !receiver.cardBusy, !receiver.downloading,
              !wirelessScenes.busy, !receiver.changingSetting, receiver.wifiConnected,
              !receiver.requestingTarget, rig.motion == nil, rig.target == nil, !rig.grabbing,
              media.pipeline.freshFrame(for: live ? .usb : .wifi) != nil else { return false }
        switch receiver.tracking {
        case .idle: guard !rig.cameraControl else { return false }
        case .locked(.some): break
        default: return false
        }
        if live { return rig.inRange && (rig.limits?.min.zoom ?? 0) > 0 && (rig.cameraControl || rig.readyToSave) }
        return receiver.videoStatus?.isVideo == true && receiver.wirelessPose?.canAim == true
            && receiver.lens != nil && receiver.videoFormat != nil && receiver.previewSize != nil
    }

    func startAutoFrame() throws {
        guard canAutoFrame, let session = receiver.wifiSession else {
            throw PocketError("Connect Wi-Fi. End recording, then choose Manual or Aim and wait for idle, or use a live DJI target.")
        }
        let usb = live, turns = look.turns
        let acquire = receiver.tracking == .idle
        wirelessScenes.manualInput()
        framingIssue = ""
        if acquire { try receiver.requestTarget(ControlInput.centerTarget) }
        rig.leaveControlToCamera(true)
        autoFrameStatus = "Reading DJI target…"
        autoFrameTask = Task { @MainActor in
            defer { autoFrameTask = nil }
            var needsStop = true
            do {
                func checkSession() throws {
                    try Task.checkCancellation()
                    guard session == receiver.wifiSession, usb == live, turns == look.turns,
                          !locked, !receiver.cardBusy, !receiver.downloading,
                          media.pipeline.freshFrame(for: usb ? .usb : .wifi) != nil else {
                        throw PocketError("Preview, recording or connection changed. Check the Pocket.")
                    }
                }
                func wait(_ reason: String, until ready: () -> Bool) async throws {
                    let start = ContinuousClock.now
                    while true {
                        try checkSession()
                        if ready() { return }
                        guard start.duration(to: .now) < .seconds(PocketLink.replyWindow) else {
                            throw PocketError("No \(reason) within \(PocketLink.replyWindow) s. Check the Pocket and try again.")
                        }
                        // Same cadence as the Pocket's 15 Hz target reports.
                        try await Task.sleep(for: .seconds(1.0 / 15))
                    }
                }
                try await wait("DJI target") {
                    if case .locked(.some) = receiver.tracking { return !receiver.requestingTarget }
                    return false
                }
                guard case let .locked(.some(box)) = receiver.tracking else { throw PocketError("Target lost.") }
                // Calculate the absolute target using the pose at acquisition,
                // not a later pose after the Pocket has moved.
                var notes = [String]()
                let usbTarget: Pose?
                var wirelessTarget: WirelessFrame?
                if usb, let p = rig.pose, let book = rig.book, book.limits.min.zoom > 0 {
                    let base = Double(book.limits.min.zoom)
                    let plan = try AutoComposition(box: box, size: sourceSize, turns: turns,
                        zoom: Double(p.zoom)/base, range: 1...(Double(book.limits.max.zoom)/base))
                    usbTarget = try plan.usbTarget(p, book: book, notes:&notes)
                } else if !usb, let pose = receiver.wirelessPose, let lens = receiver.lens,
                          let size = receiver.previewSize, let format = receiver.videoFormat {
                    usbTarget = nil
                    let plan = try AutoComposition(box: box, size: size, turns: turns, zoom: lens.factor, range: lens.range)
                    let pan = AutoComposition.axis(from:pose.pan,by:Int((plan.pan*10).rounded()),step:1,
                        within:WirelessPose.panRange,name:"Pan",units:10,notes:&notes)
                    let tilt = AutoComposition.axis(from:pose.tilt,by:Int((plan.tilt*10).rounded()),step:1,
                        within:WirelessPose.tiltRange,name:"Tilt",units:10,notes:&notes)
                    _ = try pose.duration(pan: pan, tilt: tilt)
                    wirelessTarget = WirelessFrame(pan: pan, tilt: tilt, zoom: plan.zoom, format: format.name, fps: format.fps)
                } else { throw PocketError("Lost gimbal or lens readings. Reconnect.") }
                autoFrameStatus = "Stopping ActiveTrack…"
                try receiver.requestTarget(nil)
                needsStop = false
                try await wait("tracking stop") { receiver.tracking == .idle && !receiver.requestingTarget }
                setCameraControl(false)
                autoFrameStatus = "Framing once…"
                if let target = usbTarget {
                    try await wait("stable gimbal") { rig.readyToSave && receiver.tracking == .idle }
                    rig.manual(target)
                    try await wait("position confirmation") {
                        guard let actual = rig.pose, let limits = rig.limits else { return false }
                        return rig.readyToSave && limits.near(actual,target)
                    }
                    autoFrameStatus = "Position confirmed. Check framing."
                } else if let target = wirelessTarget {
                    try await wait("stable gimbal") { wirelessScenes.canSave && receiver.tracking == .idle }
                    try wirelessScenes.frameOnce(target)
                    while wirelessScenes.busy {
                        try checkSession()
                        try await Task.sleep(for: .seconds(1.0/15))
                    }
                    autoFrameStatus = wirelessScenes.status
                }
                if !notes.isEmpty {
                    framingIssue = "Partial framing. " + notes.joined(separator:" ")
                    autoFrameStatus += " " + framingIssue
                }
            } catch {
                if needsStop, session == receiver.wifiSession {
                    try? receiver.requestTarget(nil)
                    if !Task.isCancelled {
                        let start = ContinuousClock.now
                        while session == receiver.wifiSession, receiver.requestingTarget || receiver.tracking != .idle,
                              start.duration(to: .now) < .seconds(PocketLink.replyWindow), !Task.isCancelled {
                            try? await Task.sleep(for: .seconds(1.0/15))
                        }
                        if acquire, receiver.tracking == .idle, !receiver.requestingTarget, !Task.isCancelled {
                            setCameraControl(false)
                        }
                    }
                }
                if wirelessScenes.busy { wirelessScenes.stop() }
                autoFrameStatus = Task.isCancelled ? "Framing cancelled. Check the Pocket." : error.localizedDescription
                framingIssue = autoFrameStatus
            }
        }
    }
}
