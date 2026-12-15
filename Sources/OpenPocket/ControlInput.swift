import Foundation
import PocketKit

/// Map display gestures back to the unrotated camera. UIKit-style screen y grows down.
enum ControlInput {
    static func displayBox(_ box: CGRect, turns: Int, mirrored: Bool) -> CGRect {
        var b = box
        for _ in 0..<turns {
            b = CGRect(x: 1-b.maxY, y: b.minX, width: b.height, height: b.width)
        }
        if mirrored { b.origin.x = 1-b.maxX }
        return b
    }

    // Calibrated to the aligned 141 × 166 pt face box at a 785 pt wide 16:9 preview.
    static let centerTarget = CGRect(x: (1-141.0/785)/2, y: (1-166.0/(785*9/16))/2,
                                     width: 141.0/785, height: 166.0/(785*9/16))

    static func cameraBox(_ rect: CGRect, size: CGSize, turns: Int, mirrored: Bool) throws -> CGRect {
        guard size.width > 0, size.height > 0 else { throw PocketError("Wait for the live preview.") }
        let fit = rect.standardized.intersection(CGRect(origin: .zero, size: size))
        // OpenCine's Mimo observation: shorter sides below 9% did not acquire.
        guard !fit.isNull, fit.width >= size.width * 0.09, fit.height >= size.height * 0.09 else {
            throw PocketError("DJI needs a target at least 9% per side. Selected \(Int(rect.width)) × \(Int(rect.height)) pt. Drag a larger box.")
        }
        let normalized = CGRect(x: fit.minX/size.width, y: fit.minY/size.height, width: fit.width/size.width, height: fit.height/size.height)
        let unmirrored = displayBox(normalized, turns: 0, mirrored: mirrored)
        return displayBox(unmirrored, turns: (4-turns)%4, mirrored: false)
            .intersection(CGRect(x: 0,y: 0,width: 1,height: 1))
    }

    static func cameraPoint(_ location: CGPoint, size: CGSize, turns: Int, mirrored: Bool) -> CGPoint {
        var x = location.x / size.width, y = location.y / size.height
        if mirrored { x = 1 - x }
        for _ in 0..<turns { (x,y) = (y,1-x) }
        return CGPoint(x: x, y: y)
    }

    static func cameraDirection(_ vector: CGSize, turns: Int, mirrored: Bool) -> CGPoint {
        var x = mirrored ? -vector.width : vector.width
        var y = -vector.height
        for _ in 0..<turns { (x, y) = (-y, x) }
        return CGPoint(x: x, y: y)
    }

    static func grabAngles(from origin: CGPoint, to point: CGPoint, size: CGSize, turns: Int, mirror: Bool, zoom: CGFloat) -> CGPoint {
        // DJI specifies a 20 mm equivalent lens. A 36 mm full-frame width
        // gives an approximate drag scale. The USB zoom baseline is 100.
        let width = turns.isMultiple(of: 2) ? size.width : size.height
        let focal = width * 20 / 36 * zoom
        guard focal > 0 else { return .zero }
        func ray(_ p: CGPoint) -> CGPoint {
            let v = CGSize(width: min(size.width,max(0,p.x)) - size.width/2,
                           height: min(size.height,max(0,p.y)) - size.height/2)
            let camera = ControlInput.cameraDirection(v, turns: turns, mirrored: mirror)
            return CGPoint(x: atan(camera.x / focal), y: atan(camera.y / focal))
        }
        let start = ray(origin), end = ray(point)
        return CGPoint(x: start.x-end.x, y: start.y-end.y)
    }

    static func subject(_ boxes: [CGRect], group: Bool) -> CGPoint? {
        guard let first = boxes.first else { return nil }
        let bounds = group ? boxes.dropFirst().reduce(first) { $0.union($1) }
            : boxes.reduce(first) { $0.width * $0.height >= $1.width * $1.height ? $0 : $1 }
        return CGPoint(x: bounds.midX, y: bounds.midY)
    }

    static func zoom(_ pose: Pose, by steps: Int, in limits: Limits) -> Pose {
        var result = pose
        // The 100 -> 101 trial reported no change, while 100 -> 110 moved the zoom.
        let stride = max(limits.step.zoom, 10)
        result.zoom = min(limits.max.zoom, max(limits.min.zoom, pose.zoom + stride * steps))
        return result
    }

    /// Inspect a crop at one camera pixel per display pixel, or at least
    /// double the fit scale if the monitor already approaches native size.
    static func inspectionCrop(source: CGRect, drawable: CGSize, point: CGPoint) -> CGRect {
        let fit = min(drawable.width / source.width, drawable.height / source.height)
        let scale = max(1, fit * 2)
        let w = min(source.width, drawable.width / scale)
        let h = min(source.height, drawable.height / scale)
        let x = source.minX + point.x * source.width - w / 2
        let y = source.maxY - point.y * source.height - h / 2
        return CGRect(x: max(source.minX, min(source.maxX - w, x)), y: max(source.minY, min(source.maxY - h, y)),
                      width: w, height: h)
    }

    static func fittedFrame(size: CGSize, source: CGSize, turns: Int) -> CGRect {
        let w = turns.isMultiple(of: 2) ? source.width : source.height
        let h = turns.isMultiple(of: 2) ? source.height : source.width
        let scale = min(size.width / w, size.height / h)
        return CGRect(x: (size.width - w * scale) / 2, y: (size.height - h * scale) / 2,
                      width: w * scale, height: h * scale)
    }
}

/// Accumulate fractional joystick travel. Full displacement is one measured step
/// per USB feedback cycle. Commands are based on feedback, never a velocity write.
struct StickInput {
    private var carry = CGPoint.zero
    private(set) var vector = CGPoint.zero
    var active: Bool { vector != .zero }

    mutating func set(_ position: CGPoint) {
        let scale = max(1, hypot(position.x, position.y))
        if position.x * vector.x <= 0 { carry.x = 0 }
        if position.y * vector.y <= 0 { carry.y = 0 }
        vector = CGPoint(x: position.x / scale, y: position.y / scale)
    }

    mutating func step() -> (x: Int, y: Int) {
        carry.x += vector.x; carry.y += vector.y
        let x = Int(carry.x), y = Int(carry.y)
        carry.x -= CGFloat(x); carry.y -= CGFloat(y)
        return (x, y)
    }
}

/// Grab the picture, so dragging the subject right pans the camera left.
/// Map the two screen rays from a fixed pose, never from delayed USB feedback.
struct PreviewGrab {
    let pose: Pose
    let size: CGSize
    let turns: Int
    let mirror: Bool
    let origin: CGPoint
    let limits: Limits
    let reversePan: Bool
    let reverseTilt: Bool

    func destination(_ point: CGPoint) -> Pose {
        guard size.width > 0, size.height > 0, point.x.isFinite, point.y.isFinite else { return pose }
        let delta = ControlInput.grabAngles(from: origin, to: point, size: size, turns: turns, mirror: mirror,
                                            zoom: CGFloat(pose.zoom) / CGFloat(max(1, limits.min.zoom)))
        func steps(_ angle: CGFloat, _ step: Int, _ reverse: Bool) -> Int {
            let raw = angle * 180 / .pi * CGFloat(Pose.unitsPerDegree)
            return Int((raw / CGFloat(step)).rounded()) * (reverse ? -1 : 1)
        }
        return limits.nudged(pose, horizontal: steps(delta.x,limits.step.pan,reversePan),
                            vertical: steps(delta.y,limits.step.tilt,reverseTilt))
    }
}
