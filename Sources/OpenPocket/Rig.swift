import Foundation
import PocketKit

/// Main-thread intent and feedback. At most one USB transaction batch in flight.
final class Rig: ObservableObject {
    @Published private(set) var pose: Pose?
    @Published private(set) var book: ShotBook?
    @Published private(set) var target: Pose?
    @Published private(set) var motion: Motion?
    @Published var note = ""
    @Published private(set) var cameraControl = false
    private var grab: PreviewGrab?
    private var lastGrabTarget: Pose?
    var grabbing: Bool { grab != nil }

    // This is a local interlock. It does not claim that DJI has a target.
    func leaveControlToCamera(_ enabled: Bool) {
        stopAutomation()
        cameraControl = enabled
        note = ""
    }

    func drag(from start: CGPoint, to point: CGPoint, size: CGSize, turns: Int, mirror: Bool) {
        guard !cameraControl, inRange, let pose, let book else { return }
        if grab == nil {
            stopAutomation()
            grab = PreviewGrab(pose: pose, size: size, turns: turns, mirror: mirror, origin: start,
                               limits: book.limits, reversePan: book.reversePan, reverseTilt: book.reverseTilt)
            lastGrabTarget = pose
            objectWillChange.send()
        }
        guard let grab else { return }
        let next = grab.destination(point)
        guard next != lastGrabTarget else { return }
        lastGrabTarget = next
        request(next)
    }
    func endGrab() {
        guard grab != nil else { return }
        grab = nil; lastGrabTarget = nil; objectWillChange.send()
    }
    @Published var sequence: [Shot] = []
    @Published var legSeconds = 1.0 // Existing keyframe default.
    @Published var transitionSeconds = 0.0
    private let queue = DispatchQueue(label: "org.openpocket.usb", qos: .userInitiated)
    private let storage: URL
    init(storage: URL = URL.applicationSupportDirectory.appending(path: "OpenPocket/Shots")) {
        self.storage = storage
    }
    private var device: PocketCamera?
    private var file: URL?
    private var connection = UUID()
    private var timer: Timer?
    private var pending: Pose?
    private var pendingZoomOnly = false
    private var previous: Pose?
    private var working = false
    private var stick = StickInput()
    private var started = 0.0
    private var commandTime = 0.0
    private var stable = false
    private var storeFailed = false
    var limits: Limits? { book?.limits }
    var inRange: Bool { guard let limits, let pose else { return false }; return limits.contains(pose) }
    var readyToSave: Bool { inRange && !stick.active && stable && target == nil && motion == nil && !grabbing && !cameraControl && pose != nil }

    func close() {
        stopJog()
        endGrab()
        connection = UUID()
        timer?.invalidate(); timer = nil
        device = nil; book = nil; file = nil; pose = nil; previous = nil; stable = false
        pending = nil; target = nil; working = false; motion = nil
        sequence = []; note = ""; storeFailed = false
    }

    func open() {
        close()
        let id = connection, storage = self.storage
        queue.async { [weak self] in
            let result = Result { () -> (PocketCamera, Pose, URL, ShotBook) in
                let d = try PocketCamera()
                let p = try d.feedback()
                let key = d.identity?.replacingOccurrences(of: "/", with: "_") ?? "unidentified"
                let url = storage.appending(path: "\(key).json")
                return (d, p, url, try ShotBook.load(at: url, identity: d.identity, limits: d.limits))
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, id == self.connection else { return }
                do {
                    let (device, pose, url, book) = try result.get()
                    self.device = device; self.file = url; self.book = book; self.pose = pose
                    if !self.cameraControl, self.inRange, let p = book.automaticTarget(for: device.identity, ranges: device.limits) {
                        self.request(p)
                    }
                    // PT feedback first changed around 0.1s after SET in the hardware trials.
                    let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
                    RunLoop.main.add(timer, forMode: .common)
                    self.timer = timer
                } catch { self.note = error.localizedDescription }
            }
        }
    }

    func change(_ update: (inout ShotBook) -> Void) {
        guard var value = book, let file else { return }
        update(&value)
        do {
            try value.save(at: file)
            book = value; storeFailed = false
        } catch { storeFailed = true; note = "Unable to save positions. " + error.localizedDescription }
    }

    func save(_ name: String, thumbnail: Data) {
        guard let pose, readyToSave else { note = "Wait for the camera to settle."; return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { note = "Name the position first."; return }
        change { $0.shots.append(Shot(name: clean, pose: pose, thumbnail: thumbnail)) }
    }

    func rename(_ shot: Shot, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = book?.shots.firstIndex(where: { $0.id == shot.id }) else { return }
        change { $0.shots[index].name = clean }
        if !storeFailed {
            for i in sequence.indices where sequence[i].id == shot.id { sequence[i].name = clean }
        }
    }

    func remove(_ shot: Shot) {
        change { $0.shots.removeAll { $0.id == shot.id } }
        if !storeFailed { sequence.removeAll { $0.id == shot.id } }
    }
    func recall(_ shot: Shot) {
        guard !cameraControl else { return }
        guard transitionSeconds.isFinite, transitionSeconds >= 0 else {
            note = "Use zero for instant recall or enter a positive duration."
            return
        }
        guard transitionSeconds > 0 else { manual(shot.pose); return }
        guard !cameraControl, inRange, let pose else { note = "Reframe inside the camera limits before a timed move."; return }
        stopAutomation()
        do {
            motion = try Motion(frames: [pose, shot.pose], secondsPerLeg: transitionSeconds)
            started = ProcessInfo.processInfo.systemUptime
        } catch { note = error.localizedDescription }
    }

    func manual(_ p: Pose) {
        stopAutomation()
        request(p)
    }
    private func request(_ p: Pose) {
        guard !cameraControl, let limits else { return }
        if !inRange, let pose, p.pan == pose.pan, p.tilt == pose.tilt,
           (limits.min.zoom...limits.max.zoom).contains(p.zoom) {
            stable = false; pendingZoomOnly = true; pending = p; target = p
            return
        }
        do { try limits.validate(p) } catch { note = error.localizedDescription; return }
        stable = false; note = ""; pendingZoomOnly = pose?.pan == p.pan && pose?.tilt == p.tilt; pending = p; target = p
    }
    func nudge(_ x: Int, _ y: Int) {
        guard inRange, let book, let p = pending ?? target ?? pose else { return }
        manual(book.limits.nudged(p, horizontal: book.reversePan ? -x : x, vertical: book.reverseTilt ? -y : y))
    }
    func zoom(_ direction: Int) {
        guard let limits, let p = pending ?? target ?? pose else { return }
        manual(ControlInput.zoom(p, by: direction, in: limits))
    }
    func resetZoom() {
        guard let limits, var p = pending ?? target ?? pose else { return }
        p.zoom = limits.home.zoom
        manual(p)
    }
    func jog(_ vector: CGPoint) {
        guard !cameraControl, inRange else { return }
        if !stick.active { stopAutomation() }
        stick.set(vector)
    }
    func stopJog() { stick.set(.zero) }
    func stopAutomation() {
        endGrab()
        stopJog()
        motion = nil; pending = nil; target = nil
    }
    func run(seconds: Double) {
        guard !cameraControl, inRange, let pose else { return }
        stopAutomation()
        do {
            motion = try Motion(frames: [pose] + sequence.map(\.pose), secondsPerLeg: seconds)
            started = ProcessInfo.processInfo.systemUptime
        } catch { note = error.localizedDescription }
    }
    private func tick() {
        guard let device, let book, let pose, !working else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if stick.active {
            let step = stick.step()
            if step.x != 0 || step.y != 0 {
                let next = book.limits.nudged(pose, horizontal: book.reversePan ? -step.x : step.x,
                                              vertical: book.reverseTilt ? -step.y : step.y)
                if next != pose && next != target { request(next) }
            }
        } else if let motion {
            request(motion.position(at: now - started))
            if now - started >= motion.duration { self.motion = nil }
        }
        let send = pending, id = connection
        // A queued zoom-only intent must never move the head after feedback drifts.
        let sendPT = !pendingZoomOnly && (send.map { $0.pan != pose.pan || $0.tilt != pose.tilt } ?? false)
        pending = nil; working = true
        if send != nil { commandTime = now }
        queue.async { [weak self] in
            let feedback = Result { () -> Pose in
                if let p = send {
                    try device.move(to: p, panTilt: sendPT, zoom: p.zoom != pose.zoom)
                }
                return try device.feedback()
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, id == self.connection else { return }
                self.working = false
                do { self.accept(try feedback.get()) }
                catch {
                    self.close()
                    self.note = error.localizedDescription
                }
            }
        }
    }
    private func accept(_ p: Pose) {
        guard let book else { return }
        defer { previous = p }
        // The Pocket wanders by 360 arcseconds even on a stationary mount.
        // Match the measured recall tolerance.
        let settled = previous.map { book.limits.near($0, p) } ?? false
        if pose != p { pose = p }
        guard book.limits.contains(p) else {
            if stick.active || grabbing || motion != nil { stopAutomation() }
            stable = false
            if let target, pending == nil, settled, abs(p.zoom - target.zoom) <= book.limits.step.zoom { self.target = nil }
            return
        }
        if stable != settled { stable = settled; objectWillChange.send() }
        guard !cameraControl, settled, pending == nil, motion == nil, !stick.active else { return }
        if let target {
            if book.limits.near(target, p) {
                self.target = nil
                note = target == p ? "" : "Near target. Check the live framing."
            } else {
                // Both diagnostic phases sampled for a full second. Keep watching after this warning.
                if ProcessInfo.processInfo.systemUptime - commandTime >= 1 {
                    note = "Position differs from target. Check ActiveTrack or use manual controls."
                }
                return
            }
        }
        if !grabbing && !storeFailed, book.last.map({ !book.limits.near($0, p) }) ?? true {
            change { $0.last = p }
        }
    }
}
