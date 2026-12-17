import AppKit
import AVFoundation
import Combine
import PocketKit
import PocketMCP
import UniformTypeIdentifiers

final class Studio: ObservableObject {
    @Published var namingScene = false
    @Published var sceneName = ""
    func newScene() {
        guard live, rig.readyToSave else { return }
        sceneName = "Scene " + String((rig.book?.shots.count ?? 0) + 1)
        namingScene = true
    }
    func saveScene() {
        guard live, rig.readyToSave else { error = "Wait for the camera to settle before saving."; return }
        do { rig.save(sceneName, thumbnail: try media.pipeline.thumbnail(width: StudioLayout.tile * 2)) }
        catch { self.error = error.localizedDescription }
    }
    @Published var port: LocalPort?
    @Published var shareMCPFrames = UserDefaults.standard.bool(forKey: "shareMCPFrames")
    func setFrameSharing(_ enabled: Bool) {
        shareMCPFrames = enabled
        prefs.set(enabled, forKey: "shareMCPFrames")
    }
    @Published var remoteChange: RemoteChange?
    @Published var activity: [RemoteChange] = []
    @Published var logProfile = UserDefaults.standard.string(forKey: "logProfile")
    @Published var histogram = false
    @Published var clipping = false
    @Published var peaking = false
    private var estimate = DiskEstimate()
    @Published private(set) var handLabel = ""
    private var handGate = GestureGate()
    private var diskProbeBusy = false
    private var activeTake: URL?
    func enableGestures(_ enabled: Bool) {
        handGate = GestureGate(); handLabel = ""
        look.gestures = enabled
    }
    private func receiveHand(_ cue: HandCue?, time: Double) {
        guard live, look.gestures else { return }
        let action = handGate.receive(cue, at: time)
        let label = cue?.rawValue ?? ""
        if label != handLabel { handLabel = label }
        guard !confirmSilence else { return }
        if action == .start && !locked { record() }
        if action == .stop && (recording || countdown > 0) { record() }
    }
    private func updateDisk(_ url: URL, duration: Double) {
        guard !diskProbeBusy, activeTake == url else { return }
        diskProbeBusy = true
        DispatchQueue.global(qos: .utility).async {
            let sample = DiskEstimate.measure(url)
            DispatchQueue.main.async {
                self.diskProbeBusy = false
                if self.activeTake == url, let sample {
                    self.remainingSeconds = self.estimate.observe(free: sample.free, bytes: sample.bytes, duration: duration)
                }
            }
        }
    }
    @Published var remainingSeconds: Int?
    let media = Media()
    let rig = Rig()
    let card = CardImport()
    let installer = ExtensionInstaller()
    @Published var sharing = false
    @Published var sharePending = false
    @Published var destination: CameraDestination = .obs
    @Published var allowRemoteSharing = false
    func shareCamera(_ enabled: Bool) throws {
        guard !sharePending else { throw PocketError("Wait for the virtual camera to finish switching.") }
        guard enabled != sharing else { return }
        if enabled {
            guard media.pipeline.freshFrame(for: live ? .usb : .wifi) != nil else {
                throw PocketError("Wait for live video before sharing.")
            }
            guard VirtualOutput.findDevice(destination) != nil else { throw PocketError(destination.setup) }
        }
        sharePending = true
        media.share(enabled ? destination : nil)
    }

    func toggleSharing() {
        do { try shareCamera(!sharing) } catch { self.error = error.localizedDescription }
    }
    let receiver = StatusReceiver()
    let wirelessScenes = WirelessScenes()
    @Published var look = Look() { didSet { media.setLook(look) } }
    let library = ProfileLibrary()
    @Published var profiles: [URL] = []
    @Published var lutName: String?
    @Published var status = "Looking for a Pocket 3"
    @Published var readings: CameraReadings?
    @Published var confirmSilence = false
    @Published var awaitingAccess = false
    @Published var live = false
    @Published var recordDelay = 0
    @Published private(set) var countdown = 0
    @Published private(set) var finalizing = false
    private var countdownTask: Task<Void, Never>?
    var locked: Bool { busy || countdown > 0 }
    var recordLabel: String {
        if countdown > 0 { return "Cancel countdown" }
        if recording { return "Stop recording" }
        if busy { return finalizing ? "Saving…" : "Starting…" }
        return "Record"
    }
    var enabledForRecording: Bool { recording || countdown > 0 || (live && !busy && audioReady) }
    var sourceSize: CGSize {
        CGSize(width: Int(resolution.size.0), height: Int(resolution.size.1))
    }
    @Published var error = ""
    @Published var framingIssue = ""
    @Published var autoFrameStatus = ""
    @Published var autoFrameTask: Task<Void,Never>?
    @Published var recording = false
    @Published private(set) var paused = false
    func togglePause() {
        guard recording else { return }
        paused.toggle()
        media.setPaused(paused)
    }
    func trashLastTake(_ file: URL) {
        guard !locked, file == lastFile else { return }
        do {
            try FileManager.default.trashItem(at: file, resultingItemURL: nil)
            lastFile = nil; summary = ""; seconds = 0; dropped = 0
        } catch { self.error = error.localizedDescription }
    }
    @Published var busy = false
    @Published var seconds = 0
    @Published var dropped = 0
    @Published var lastFile: URL?
    @Published var summary = ""
    let meter = AudioMeter()
    @Published private(set) var hasAudio = false
    var audioReady: Bool { micID.isEmpty || hasAudio }
    var selectedMic: AVCaptureDevice? { mics.first { PocketAudio.id($0) == micID } }
    @Published var listening = false { didSet { media.audioMix(mix, listen: listening) } }
    @Published var mix = MacMix() { didSet { media.audioMix(mix, listen: listening) } }
    @Published private(set) var pocketMix = PocketMix.waiting
    @Published var routeNote = ""
    @Published private(set) var autoMic = true
    private var probe = MixProbe()
    private var routing = MicRouting()
    private var deferredDiscovery = false
    private var receivers: [String] {
        mics.filter { MicRouting.receiver($0.localizedName) }.map(PocketAudio.id)
    }
    var inputName: String {
        selectedMic.map(PocketAudio.name) ?? (micID.isEmpty ? "Video only" : "Input missing")
    }
    func selectMic(_ id: String) {
        guard !locked, id.isEmpty || mics.contains(where: { PocketAudio.id($0) == id }) else { return }
        routing.select(id, receivers: receivers)
        prefs.set(id, forKey: "micID")
        routeNote = ""
        if id != micID { listening = false; micID = id; configure() }
    }
    func automaticMic(_ enabled: Bool) {
        guard !locked else { return }
        autoMic = enabled
        routing.automatic = enabled
        prefs.set(!enabled, forKey: "manualAudioOnly")
        routing.select(routing.preferred, receivers: [])
        discover()
    }
    @Published var mics: [AVCaptureDevice] = []
    @Published var micID = ""
    @Published var codec = UserDefaults.standard.string(forKey: "codec").flatMap(MovieCodec.init(rawValue:)) ?? .hevc {
        didSet { prefs.set(codec.rawValue, forKey: "codec") }
    }
    @Published var resolution: Resolution = .uhd
    @Published var fps = 30
    @Published var folder = UserDefaults.standard.url(forKey: "output") ?? URL.moviesDirectory.appending(path: "OpenPocket")
    var quitAfterRecording = false
    private var observers = Set<AnyCancellable>()
    private var cameraID: String?
    private var activeMicID: String?
    private var started = false
    private var controlStarted = false
    private var request: UUID?
    private let prefs = UserDefaults.standard
    var accessDenied: Bool { [.denied,.restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) }

    func aimWireless(pan: Int, tilt: Int) throws {
        guard !live, !rig.cameraControl else { throw PocketError("Choose Aim in the wireless viewfinder first.") }
        guard !wirelessScenes.busy else { throw PocketError("Cancel the wireless preset before aiming.") }
        wirelessScenes.manualInput()
        try receiver.aim(pan: pan, tilt: tilt)
        if !framingIssue.isEmpty { framingIssue = "" }
    }

    func changeLens(zoom: Double? = nil, focus: CGPoint? = nil) throws {
        guard !live, !wirelessScenes.busy else { throw PocketError("Use standalone Video and finish any preset first.") }
        guard focus == nil || look.radial == 0 || look.compareOriginal else {
            throw PocketError("Disable lens correction or compare original before choosing a focus point.")
        }
        try receiver.adjustLens(zoom: zoom, focus: focus)
        wirelessScenes.manualInput()
    }

    func nudge(_ x: Int, _ y: Int) {
        guard autoFrameTask == nil else { return }
        guard !live, receiver.wifiConnected else { rig.nudge(x,y); return }
        guard let pose = receiver.wirelessPose, !rig.cameraControl else { return }
        let delta = ControlInput.cameraDirection(CGSize(width: x, height: -y), turns: look.turns, mirrored: look.mirror)
        // One degree per arrow press, measured on the desk-mounted Pocket 3.
        do { try aimWireless(pan: pose.pan + Int(delta.x)*10, tilt: pose.tilt + Int(delta.y)*10) }
        catch { self.framingIssue = error.localizedDescription }
    }

    func selectTarget(_ box: CGRect?) throws {
        guard receiver.wifiConnected else { throw PocketError("Connect to your Pocket Wi-Fi in the gimbal menu.") }
        if box != nil {
            guard live || receiver.previewSize != nil else { throw PocketError("Wait for live USB or Wi-Fi video.") }
            guard look.radial == 0 || look.compareOriginal else {
                throw PocketError("Turn off radial correction or compare the original before selecting a subject.")
            }
        }
        setCameraControl(true)
        try receiver.requestTarget(box)
        framingIssue = ""
    }

    func setCameraControl(_ value: Bool) {
        if !value && (receiver.requestingTarget || receiver.trackingLabel == "locked") {
            error = "Stop DJI tracking before switching to Manual."
            return
        }
        framingIssue = ""
        rig.leaveControlToCamera(value)
        prefs.set(value, forKey: "cameraControl")
    }

    func start() {
        guard !started else { return }
        started = true
        wirelessScenes.attach(self)
        if prefs.bool(forKey: "localMCP") { enableMCP(true) }
        card.observeMounts()
        media.event = { [weak self] event in DispatchQueue.main.async { self?.receive(event) } }
        media.pipeline.onHand = { [weak self] cue, time in
            DispatchQueue.main.async { self?.receiveHand(cue, time: time) }
        }
        rig.leaveControlToCamera(prefs.bool(forKey: "cameraControl"))
        receiver.onPicture = { [weak self] image in
            guard let self, self.cameraID == nil else { return }
            self.media.monitorWireless(image, color: self.receiver.color, sameLUT: self.lutName != nil && self.lutName == self.logProfile)
        }
        receiver.onTarget = { [weak self] in
            if let self, !self.framingIssue.isEmpty { self.framingIssue = "" }
            if self?.rig.cameraControl == false { self?.setCameraControl(true) }
        }
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.publisher(for: name).receive(on: DispatchQueue.main).sink { [weak self] _ in
                self?.discover()
            }.store(in: &observers)
        }
        resolution = prefs.string(forKey: "resolution").flatMap(Resolution.init(rawValue:)) ?? .uhd
        fps = prefs.object(forKey: "fps") as? Int ?? 30
        micID = prefs.string(forKey: "micID") ?? ""
        routing.preferred = micID
        autoMic = !prefs.bool(forKey: "manualAudioOnly")
        routing.automatic = autoMic
        look.turns = prefs.integer(forKey: "turns") % 4
        look.mirror = prefs.bool(forKey: "mirror")
        discover(force: true)
        do { try loadProfiles() } catch { self.error = error.localizedDescription }
    }

    private func discover(force: Bool = false) {
        mics = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone,.external], mediaType: .audio, position: .unspecified).devices
        let cameras = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified)
            .devices.filter { $0.modelID == "UVC Camera VendorID_11427 ProductID_35" && $0.localizedName.contains("Pocket3") }
        let camera = cameras.count == 1 ? cameras.first : nil
        if let previous = mics.first(where: { $0.uniqueID == routing.preferred && $0.modelID == PocketAudio.model }) {
            routing.preferred = PocketAudio.id(previous)
            prefs.set(routing.preferred, forKey: "micID")
        }
        // Preserve the writer and the selected audio track for the duration
        // of a take. A physical camera disconnect still tears down capture.
        if locked && cameraID == camera?.uniqueID {
            deferredDiscovery = true
            if !micID.isEmpty && selectedMic == nil {
                meter.levels = nil; hasAudio = false; listening = false
                probe = MixProbe(); pocketMix = .waiting
                routeNote = "Microphone disconnected. Audio may be missing."
                if countdown > 0 { cancelCountdown() }
            }
            return
        }
        deferredDiscovery = false
        let route = routing.resolve(available: mics.map(PocketAudio.id), receivers: receivers)
        if route != micID {
            listening = false
            micID = route
            routeNote = route == routing.preferred ? "Restored " + inputName :
                route == PocketAudio.route ? "Selected input missing. Using Pocket audio." : "Switched to " + inputName
        }
        let missing = !micID.isEmpty && selectedMic == nil
        if missing && camera != nil {
            listening = false
            error = "Selected microphone unavailable. Reconnect it or choose another input in Capture."
        }
        guard force || cameraID != camera?.uniqueID || activeMicID != selectedMic?.uniqueID else { return }
        activeMicID = selectedMic?.uniqueID
        probe = MixProbe(); pocketMix = .waiting
        confirmSilence = false
        meter.levels = nil
        hasAudio = false
        readings = nil
        if !missing || camera == nil { error = "" }
        if cameraID != camera?.uniqueID || camera == nil || rig.book == nil {
            if cameraID != nil && cameraID != camera?.uniqueID { receiver.disconnectWiFi(); receiver.attachUSB(nil) }
            rig.close(); controlStarted = false
        }
        cameraID = camera?.uniqueID
        cancelCountdown()
        rig.stopAutomation()
        enableGestures(false)
        awaitingAccess = false
        live = false
        let id = UUID()
        request = id
        guard let camera else {
            status = cameras.isEmpty ? "Connect a Pocket 3 and select Webcam" : "Connect only one Pocket 3"
            media.connect(camera: nil, resolution: resolution, fps: fps, mic: nil, listen: false)
            return
        }
        awaitingAccess = AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
        status = awaitingAccess ? "Allow camera access" : "Starting camera…"
        let mic = selectedMic
        Task { @MainActor in
            let videoAllowed = await AVCaptureDevice.requestAccess(for: .video)
            guard request == id else { return }
            awaitingAccess = false
            guard videoAllowed else { status = "Camera access is off"; return }
            if mic != nil && AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                awaitingAccess = true
                status = "Allow microphone access"
            }
            let audioAllowed = mic == nil ? true : await AVCaptureDevice.requestAccess(for: .audio)
            guard request == id else { return }
            awaitingAccess = false
            status = "Starting camera…"
            if !audioAllowed {
                listening = false
                error = "Enable Microphone in System Settings or select Video only in Capture."
            }
            media.connect(camera: camera, resolution: resolution, fps: fps, mic: audioAllowed ? mic : nil, listen: listening)
        }
    }

    func configure() {
        guard !locked else { return }
        if resolution == .small && fps == 24 { fps = 30 }
        if micID.isEmpty { listening = false }
        prefs.set(resolution.rawValue, forKey: "resolution")
        prefs.set(fps, forKey: "fps")
        error = ""
        discover(force: true)
    }
    func rotate() { look.turns = (look.turns + 1) % 4; prefs.set(look.turns, forKey: "turns") }
    func mirror() { look.mirror.toggle(); prefs.set(look.mirror, forKey: "mirror") }

    private func receive(_ event: MediaEvent) {
        switch event {
        case .readings(let value): readings = value
        case .sharing(let active,let issue):
            sharePending = false
            sharing = active
            if let issue { error = issue }
        case .live(let label):
            live = true; status = label
            receiver.attachUSB(cameraID)
            if !controlStarted { rig.open(); controlStarted = true }
        case .stopped: cancelCountdown(); live = false
        case .issue(let message):
            guard cameraID != nil || recording else { return }
            cancelCountdown(); rig.stopAutomation(); live = false; error = message; status = "Check your camera settings"
        case .meter(let levels):
            guard selectedMic != nil, live else { return }
            if micID == PocketAudio.route {
                probe.observe(levels)
                if pocketMix != probe.result { pocketMix = probe.result }
            }
            meter.levels = levels
            if !hasAudio { hasAudio = true }
        case .recording: recording = !finalizing
        case .progress(let duration, let missed, let url):
            seconds = Int(duration); dropped = missed
            updateDisk(url, duration: duration)
        case .finished(let url, let message):
            activeTake = nil; remainingSeconds = nil
            finalizing = false; busy = false; recording = false; paused = false; lastFile = url; summary = message
            if url == nil { error = message }
            if quitAfterRecording { shutdown() }
            else if deferredDiscovery { discover() }
        }
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = 0
        if deferredDiscovery && !busy { discover() }
    }

    func record() {
        if countdown > 0 { cancelCountdown(); return }
        if recording { stopRecording(); return }
        guard live, !busy, audioReady else { return }
        if !micID.isEmpty && (meter.levels?.hasSignal != true || mix.scale == 0) { confirmSilence = true; return }
        startTake()
    }

    func startTake() {
        guard live, !locked, audioReady, autoFrameTask == nil else { return }
        guard recordDelay >= 0 else { error = "Countdown must be zero or more seconds. Change it in Capture."; return }
        guard recordDelay > 0 else { beginRecording(); return }
        countdown = recordDelay
        countdownTask = Task { @MainActor [weak self] in
            while let self, self.countdown > 0 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard !Task.isCancelled, self.live else { return }
                self.countdown -= 1
            }
            guard !Task.isCancelled else { return }
            self?.countdownTask = nil
            self?.beginRecording()
        }
    }

    private func beginRecording() {
        guard live, !busy, audioReady else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
            let url = folder.appending(path: "Pocket \(name) \(UUID().uuidString).mov")
            busy = true; seconds = 0; dropped = 0; summary = ""; error = ""
            estimate = DiskEstimate()
            activeTake = url
            media.begin(url, codec: codec)
        } catch { self.error = error.localizedDescription }
    }
    func stopRecording() { finalizing = true; recording = false; media.stop() }
    @Published var lastPhoto: URL?
    @Published private(set) var savingPhoto = false
    func savePhoto() {
        guard live, !savingPhoto, let frame = media.pipeline.frame() else { return }
        let folder = self.folder, context = media.pipeline.context
        savingPhoto = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () -> URL in
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let name = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
                let file = folder.appending(path: "Still \(name) \(UUID().uuidString).jpg")
                try context.writeJPEGRepresentation(of: frame, to: file, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
                return file
            }
            DispatchQueue.main.async {
                self.savingPhoto = false
                do { self.lastPhoto = try result.get() } catch { self.error = error.localizedDescription }
            }
        }
    }
    func revealFolder() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if !NSWorkspace.shared.open(folder) { error = "Could not open the recordings folder." }
        } catch { self.error = error.localizedDescription }
    }
    func shutdown() {
        autoFrameTask?.cancel()
        port = nil
        request = nil
        cancelCountdown()
        rig.close()
        receiver.disconnectWiFi()
        receiver.stop()
        media.shutdown { NSApp.reply(toApplicationShouldTerminate: true) }
    }
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.prompt = "Save recordings here"
        if panel.runModal() == .OK, let url = panel.url { folder = url; prefs.set(url, forKey: "output") }
    }
}
