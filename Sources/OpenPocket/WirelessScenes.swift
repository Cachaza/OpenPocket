import Combine
import Foundation
import PocketKit
import PocketMCP

/// One main-run-loop owner for wireless scene storage and serial, feedback-driven recalls.
final class WirelessScenes: ObservableObject {
    @Published private var book: WirelessSceneBook?
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    @Published private(set) var unavailable = "Connect in standalone Video mode."
    @Published private(set) var settingsIssue = ""
    @Published private(set) var hasMic = false
    var scenes: [WirelessScene] { book?.scenes ?? [] }
    var automatic: Bool { book?.automatic == true }
    var canSave: Bool { !busy && unavailable.isEmpty }
    var canSaveSettings: Bool { canSave && settingsIssue.isEmpty }

    private let folder: URL
    init(folder: URL = URL.applicationSupportDirectory.appending(path: "OpenPocket/WirelessScenes")) {
        self.folder = folder
    }

    private weak var studio: Studio?
    private var subscriptions = Set<AnyCancellable>()
    private var checkScheduled = false
    private var anchor: WirelessFrame?
    private var settleCheck: DispatchWorkItem?
    private var deadline: DispatchWorkItem?
    private var zoomWait: DispatchWorkItem?
    private var restorePending = false {
        didSet { if !restorePending { zoomWait?.cancel(); zoomWait = nil } }
    }
    private var protectLast = false

    private final class Recall {
        let title: String
        let target: WirelessFrame
        let settings: WirelessSettings?
        var changes: [CameraSetting]
        var waitingForSetting = false
        var sentZoom = false
        var sentAim = false
        init(_ title: String, _ target: WirelessFrame, _ settings: WirelessSettings?, _ changes: [CameraSetting]) {
            self.title = title; self.target = target; self.settings = settings; self.changes = changes
        }
    }
    private var recall: Recall?

    func attach(_ studio: Studio) {
        guard self.studio == nil else { return }
        self.studio = studio
        studio.receiver.$wifiName.removeDuplicates().sink { [weak self] in self?.open($0) }.store(in: &subscriptions)
        // Published values change after objectWillChange. Coalesce telemetry on the next main turn.
        studio.receiver.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &subscriptions)
        studio.rig.$cameraControl.sink { [weak self] _ in self?.schedule() }.store(in: &subscriptions)
        studio.$live.sink { [weak self] _ in self?.schedule() }.store(in: &subscriptions)
        $busy.dropFirst().sink { [weak studio] _ in studio?.objectWillChange.send() }.store(in: &subscriptions)
    }

    private func schedule() {
        guard !checkScheduled else { return }
        checkScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.checkScheduled = false
            self?.check()
        }
    }

    private func open(_ name: String?) {
        let interrupted = busy
        finish(interrupted ? "Disconnected during recall. Check framing and settings on the Pocket." : "")
        restorePending = false; protectLast = false; book = nil
        resetAnchor(nil)
        unavailable = "Wait for an idle Video preview."
        guard let name else { return }
        do {
            book = try WirelessSceneBook.load(identity: WirelessSceneBook.key(name), folder: folder)
            restorePending = automatic && book?.last != nil
        } catch { status = "Cannot open wireless scenes. " + error.localizedDescription }
    }

    private func saveBook(_ change: (inout WirelessSceneBook) -> Void) throws {
        guard var value = book, let name = studio?.receiver.wifiName,
              try WirelessSceneBook.key(name) == value.identity else { throw PocketError("Reconnect the same Pocket first.") }
        change(&value)
        try value.save(folder: folder)
        book = value
    }

    private func frame() throws -> WirelessFrame {
        guard let studio, let book, !studio.live, !studio.locked else { throw PocketError("Connect in standalone Video mode.") }
        let r = studio.receiver
        guard r.wifiConnected, !r.hasUSB, let name = r.wifiName, try WirelessSceneBook.key(name) == book.identity,
              r.videoStatus?.isVideo == true, r.previewSize != nil, let format = r.videoFormat else {
            throw PocketError("Wait for a live wireless preview and the Pocket’s Video format.")
        }
        guard !r.cardBusy, !r.downloading else { throw PocketError("Wait for SD recording and transfer to finish.") }
        guard !studio.rig.cameraControl, !r.requestingTarget, r.trackingLabel == "idle" else {
            throw PocketError("Stop tracking and choose Aim.")
        }
        guard let pose = r.wirelessPose else { throw PocketError("Wait for fresh wireless gimbal readings.") }
        if !pose.canAim { _ = try pose.duration(pan: pose.pan, tilt: pose.tilt) }
        return WirelessFrame(pan: pose.pan, tilt: pose.tilt, zoom: r.wirelessZoom, format: format.name, fps: format.fps)
    }

    private func resetAnchor(_ value: WirelessFrame?) {
        settleCheck?.cancel(); settleCheck = nil
        anchor = value
        guard value != nil else { return }
        // Require stability for the link's existing three-report freshness window.
        let wake = DispatchWorkItem { [weak self] in
            self?.settleCheck = nil
            self?.check()
        }
        settleCheck = wake
        DispatchQueue.main.asyncAfter(deadline: .now() + WirelessPose.freshness, execute: wake)
    }

    private func settledFrame() throws -> WirelessFrame {
        let current = try frame()
        if !current.sameReading(as: anchor) { resetAnchor(current) }
        guard settleCheck == nil else { throw PocketError("Wait for the gimbal to settle.") }
        guard studio?.receiver.changingSetting == false else { throw PocketError("Wait for camera settings to be confirmed.") }
        return current
    }

    func manualInput() {
        restorePending = false; protectLast = false
        resetAnchor(nil)
        schedule()
    }

    private func check() {
        guard let studio, let book else { return }
        let r = studio.receiver
        if restorePending && (studio.live || studio.rig.cameraControl || r.trackingLabel == "locked"
            || r.requestingTarget || r.cardBusy || r.downloading || r.wirelessPose?.canAim == false) {
            restorePending = false; protectLast = true
            status = "Automatic recall skipped. Choose Aim and reframe when the camera is idle."
        }
        if let recall {
            do { try advance(recall, receiver: r) }
            catch { failed(error) }
            if busy { return }
        }
        let current: WirelessFrame
        do {
            current = try settledFrame()
            if !unavailable.isEmpty { unavailable = "" }
        } catch {
            if (try? frame()) == nil && anchor != nil { resetAnchor(nil) }
            if unavailable != error.localizedDescription { unavailable = error.localizedDescription }
            return
        }
        if hasMic != (r.pocketMic != nil) { hasMic = r.pocketMic != nil }
        do {
            let settings = try WirelessSettings.read(r)
            _ = try settings.changes(from: settings, fps: current.fps)
            if !settingsIssue.isEmpty { settingsIssue = "" }
        } catch {
            if settingsIssue != error.localizedDescription { settingsIssue = error.localizedDescription }
        }
        if restorePending, let last = book.last {
            // Lens status can arrive after video. A late topic must never trigger
            // an unexpected move well after the initial connection.
            if last.zoom != nil && current.zoom == nil {
                if zoomWait == nil {
                    let wait = DispatchWorkItem { [weak self] in
                        self?.restorePending = false
                        self?.protectLast = true
                        self?.status = "Automatic recall skipped. No zoom report within \(PocketLink.replyWindow) s. Check the lens."
                    }
                    zoomWait = wait
                    DispatchQueue.main.asyncAfter(deadline: .now() + PocketLink.replyWindow, execute: wait)
                }
                return
            }
            restorePending = false
            do { try begin("Last framing", target: last, settings: nil) }
            catch { failed(error) }
        } else if automatic, !protectLast, !current.sameReading(as: book.last) {
            if current.zoom == nil && book.last?.zoom != nil { return }
            do { try saveBook { $0.last = current } }
            catch { protectLast = true; status = "Cannot save the last framing. " + error.localizedDescription }
        }
    }

    func setAutomatic(_ enabled: Bool) throws {
        let current = enabled ? try settledFrame() : nil
        try saveBook { $0.automatic = enabled; $0.last = current }
        restorePending = false; protectLast = false
        status = enabled ? "The last settled framing will be recalled on reconnect." : "Automatic recall off."
    }

    func save(_ name: String, includeSettings: Bool) throws {
        guard !busy, let studio else { throw PocketError("Wait for the current recall to finish.") }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw PocketError("Enter a scene name.") }
        let current = try settledFrame()
        let settings = includeSettings ? try WirelessSettings.read(studio.receiver) : nil
        if let settings { _ = try settings.changes(from: settings, fps: current.fps) }
        let image = try studio.media.pipeline.thumbnail(width: StudioLayout.tile * 2)
        let item = WirelessScene(id: UUID(), name: clean, frame: current, thumbnail: image, settings: settings)
        try saveBook { $0.scenes.append(item) }
        status = "Saved " + clean
    }

    func remove(_ scene: WirelessScene) throws {
        try saveBook { $0.scenes.removeAll { $0.id == scene.id } }
        status = "Removed " + scene.name
    }

    func frameOnce(_ target: WirelessFrame) throws {
        try begin("Auto frame", target: target, settings: nil)
    }

    func apply(_ scene: WirelessScene) throws {
        guard scenes.contains(scene) else { throw PocketError("Choose a scene saved for this Pocket.") }
        try begin(scene.name, target: scene.frame, settings: scene.settings)
    }

    private func begin(_ title: String, target: WirelessFrame, settings: WirelessSettings?) throws {
        guard !busy, let r = studio?.receiver else { throw PocketError("Wait for the current recall to finish.") }
        let current = try settledFrame()
        guard target.valid, target.sameFormat(current) else {
            throw PocketError("This scene needs \(target.format) at \(target.fps) fps. Change the Pocket from \(current.format) at \(current.fps) fps first.")
        }
        if let zoom = target.zoom {
            guard let range = r.zoomRange, r.wirelessZoom != nil else { throw PocketError("Wait for wireless zoom feedback before recalling this scene.") }
            guard range.contains(zoom) else { throw PocketError("Scene zoom \(zoom)× exceeds \(range.lowerBound)…\(range.upperBound)×. Choose the saved camera mode.") }
        }
        let changes = try settings?.changes(from: WirelessSettings.read(r), fps: current.fps) ?? []
        let request = Recall(title, target, settings, changes)
        recall = request; busy = true; restorePending = false; protectLast = true
        status = "Applying " + title
        do { try advance(request, receiver: r) }
        catch { failed(error); throw error }
    }

    private func advance(_ request: Recall, receiver r: StatusReceiver) throws {
        let current = try frame(), target = request.target
        guard current.sameFormat(target) else { throw PocketError("Video format changed during recall.") }
        if request.waitingForSetting {
            if r.changingSetting { return }
            guard r.settingConfirmed else { throw PocketError(r.settingMessage) }
            request.waitingForSetting = false
        }
        guard !r.changingSetting else { throw PocketError("A separate camera setting interrupted recall.") }
        if !request.changes.isEmpty {
            try r.apply(request.changes.removeFirst())
            request.waitingForSetting = true
            return
        }
        if let zoom = target.zoom, !target.matchesZoom(current), !request.sentZoom {
            guard current.zoom != nil else { throw PocketError("Lost wireless zoom feedback.") }
            try r.setZoom(zoom)
            request.sentZoom = true; request.waitingForSetting = true
            return
        }
        if !target.closeAngles(current), !request.sentAim {
            guard let pose = r.wirelessPose else { throw PocketError("Lost gimbal feedback.") }
            let duration = try pose.duration(pan: target.pan, tilt: target.tilt)
            try r.aim(pan: target.pan, tilt: target.tilt)
            request.sentAim = true
            resetAnchor(nil)
            startDeadline(duration + PocketLink.replyWindow)
            return
        }
        if deadline == nil { startDeadline(PocketLink.replyWindow) }
        guard let settled = try? settledFrame(), target.matches(settled) else { return }
        if let settings = request.settings {
            guard let actual = try? WirelessSettings.read(r),
                  try settings.changes(from: actual, fps: current.fps).isEmpty else { return }
        }
        protectLast = false
        finish("Confirmed " + request.title + " · " + settled.description)
    }

    private func startDeadline(_ duration: TimeInterval) {
        deadline?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.failed(PocketError("Final readback did not match within \(duration) s. Check the Pocket before retrying."))
        }
        deadline = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private func failed(_ error: Error) {
        protectLast = true
        finish("Recall stopped. " + error.localizedDescription + " Check any changes already sent.")
    }

    func stop() {
        guard busy else { return }
        finish("Recall cancelled. The Pocket may complete an action already sent.")
    }

    private func finish(_ message: String) {
        deadline?.cancel(); deadline = nil
        recall = nil; busy = false; status = message
        schedule()
    }

    func addStatus(to result: inout Object) {
        result["wirelessScenes"] = scenes.map { item -> Object in
            var values: Object = ["id":item.id.uuidString, "name":item.name, "includeSettings":item.settings != nil,
                                  "panDegrees":Double(item.frame.pan)/10, "tiltDegrees":Double(item.frame.tilt)/10,
                                  "format":item.frame.format, "fps":item.frame.fps]
            values["zoom"] = item.frame.zoom
            values["settingsSummary"] = item.settings?.summary
            return values
        }
        result["wirelessSceneBusy"] = busy
        result["wirelessSceneStatus"] = status
        result["wirelessAutoRestore"] = automatic
        result["wirelessCanSave"] = canSave
        result["wirelessCanSaveSettings"] = canSaveSettings
    }

    func command(_ name: String, _ args: Object) throws -> String {
        switch name {
        case "save_wireless_scene":
            try save(args["name"] as? String ?? "", includeSettings: args["includeSettings"] as? Bool ?? false)
        case "recall_wireless_scene":
            guard let id = args["id"] as? String, let scene = scenes.first(where: { $0.id == UUID(uuidString: id) }) else {
                throw CommandError("Unknown wireless scene. Choose an id from wirelessScenes for this Pocket.")
            }
            try apply(scene)
        case "stop_wireless_scene":
            guard busy else { throw CommandError("No wireless recall in progress.") }
            stop()
        default: throw CommandError("Unknown wireless scene command.")
        }
        return status
    }
}
