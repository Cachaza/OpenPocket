import SwiftUI
import CoreBluetooth
import CoreVideo
import PocketKit

final class StatusReceiver: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var devices: [CBPeripheral] = []
    @Published var message = ""
    @Published var active = false
    @Published var battery: Int?
    @Published var cameraState: String?
    @Published var storage: CameraStorage?
    @Published var exposure: CameraExposure?
    @Published private(set) var wirelessPose: WirelessPose?
    @Published private(set) var tracking: CameraTracking?
    @Published private(set) var canReadTracking = false
    @Published private(set) var lastTrackingReport = ""
    @Published private(set) var wifiName: String?
    @Published private(set) var wifiMessage = ""
    @Published private(set) var requestingTarget = false
    @Published private(set) var wifiExposure: String?
    @Published private(set) var exposureMode: String?
    @Published private(set) var wifiReading: CameraExposure?
    @Published private(set) var balance: PocketWhiteBalance?
    @Published private(set) var changingSetting = false
    @Published private(set) var settingConfirmed = false
    @Published private(set) var lens: PocketLens?
    @Published private(set) var focusMode: PocketFocusMode?
    @Published private(set) var pendingFocusMode: PocketFocusMode?
    var focusModeReady: Bool {
        wifiConnected && focusMode != nil && (hasUSB || videoStatus?.isVideo == true)
            && tracking == .idle && !requestingTarget && !sdPending && !changingSetting && !downloading
    }
    var wirelessZoom: Double? { lens?.factor }
    var zoomRange: ClosedRange<Double>? { lens?.range }
    @Published private(set) var wirelessMeter: PocketMeter?
    @Published var autoImport = UserDefaults.standard.bool(forKey: "autoImportSD") {
        didSet { UserDefaults.standard.set(autoImport, forKey: "autoImportSD") }
    }
    private var take = TakeImport()
    private(set) var takeAudio = TakeAudioCheck()
    @Published private(set) var settingMessage = ""
    @Published private(set) var wifiConnected = false
    @Published private(set) var videoStatus: PocketVideoStatus?
    @Published private(set) var videoFormat: PocketVideoFormat?
    @Published private(set) var color: PocketColor?
    @Published private(set) var downloading = false
    @Published private(set) var importStatus = ""
    @Published private(set) var importedClip: URL?
    private(set) var importPercent: Int?
    private var transferID: UUID?
    private var download: Task<Void,Never>?
    @Published private(set) var sdPending = false
    @Published private(set) var sdMessage = ""
    @Published private(set) var previewMessage = ""
    @Published private(set) var previewSize: CGSize?
    private(set) var decodedPictures = 0
    var onPicture: ((CVPixelBuffer?) -> Void)?
    var cardBusy: Bool { sdPending || videoStatus.map { $0.isVideo && ($0.state != .idle || $0.writing) } == true }
    private var link: PocketLink?
    var wifiSession: ObjectIdentifier? { link.map(ObjectIdentifier.init) }
    @Published private(set) var pocketMic: PocketMicState?
    @Published private(set) var channels: PocketChannels?
    @Published private(set) var autoJoin = false
    @Published private(set) var selectedName: String?
    @Published private var joining: PocketWiFi?
    private var expectedName: String?
    private var usbID: String?
    var hasUSB: Bool { usbID != nil }
    var wifiActive: Bool { link != nil || joining != nil }
    var nearby: [String] { devices.compactMap(\.name).filter { $0.lowercased().hasPrefix("osmopocket3-") } }
    var remembered: String? {
        guard let usbID, UserDefaults.standard.string(forKey: "wifiUSB") == usbID else { return nil }
        return UserDefaults.standard.string(forKey: "wifiCamera")
    }

    func attachUSB(_ id: String?) {
        guard id != usbID else { return }
        usbID = id
        autoJoin = remembered != nil
        if let remembered, !wifiActive { joinWiFi(remembered) }
    }

    func rememberWiFi(_ enabled: Bool) {
        let prefs = UserDefaults.standard
        if enabled {
            guard let name = wifiName, let usbID else { return }
            prefs.set(name, forKey: "wifiCamera"); prefs.set(usbID, forKey: "wifiUSB")
        } else {
            prefs.removeObject(forKey: "wifiCamera"); prefs.removeObject(forKey: "wifiUSB")
        }
        autoJoin = enabled
    }

    func joinWiFi(_ name: String) {
        guard !wifiActive, name.lowercased().hasPrefix("osmopocket3-") else { return }
        expectedName = name
        if PocketWiFi.onCameraSubnet { connectWiFi(); return }
        if selectedName != nil && selectedName != name { stop() }
        wifiMessage = "Looking for the selected Pocket over Bluetooth…"
        joining = PocketWiFi(name: name) { [weak self] event in
            guard let self else { return }
            switch event {
            case .progress(let note): self.wifiMessage = note
            case .ready: self.joining = nil; self.connectWiFi()
            case .failed(let reason): self.disconnectWiFi(); self.wifiMessage = reason
            }
        }
        if selectedName == name { pairIfReady() }
        else if let device = devices.first(where: { $0.name == name }) { connect(device) }
        else { scan() }
    }

    private func pairIfReady() {
        guard let joining, let camera = selected, camera.name == joining.name,
              let writer = dataChannel, canReadTracking,
              writer.service?.characteristics?.contains(where: { $0.uuid == CBUUID(string: "FFF4") && $0.isNotifying }) == true else { return }
        let prefs = UserDefaults.standard
        let identifier = prefs.string(forKey: "pocketPairingID").flatMap(UUID.init(uuidString:)) ?? UUID()
        prefs.set(identifier.uuidString, forKey: "pocketPairingID")
        joining.pair(identifier: identifier) { [weak camera, weak writer] bytes in
            guard let camera, let writer, camera.canSendWriteWithoutResponse else { return }
            camera.writeValue(bytes, for: writer, type: .withoutResponse)
        }
    }
    var onTarget: (() -> Void)?
    private var expiry: Task<Void,Never>?
    private weak var dataChannel: CBCharacteristic?
    var trackingLabel: String {
        switch tracking {
        case .locked: "locked"
        case .idle: "idle"
        case nil: "unknown"
        }
    }

    func connectWiFi() {
        guard !wifiActive else { return }
        let session = PocketLink { [weak self] event in self?.handle(event) }
        link = session
        wifiMessage = "Looking for the Pocket on Wi-Fi…"
        session.connect()
    }

    func disconnectWiFi() {
        let wasBusy = cardBusy
        download?.cancel(); download = nil; transferID = nil; importPercent = nil
        downloading = false; importStatus = ""; importedClip = nil
        joining?.cancel(); joining = nil; expectedName = nil
        link?.disconnect(); link = nil
        pocketMic = nil; channels = nil
        focusMode = nil; pendingFocusMode = nil
        if previewSize != nil { onPicture?(nil) }
        decodedPictures = 0; previewSize = nil; previewMessage = ""
        wirelessPose = nil; lens = nil; wirelessMeter = nil; settingConfirmed = false; take = TakeImport(); takeAudio = TakeAudioCheck()
        videoStatus = nil; videoFormat = nil; color = nil; sdPending = false
        sdMessage = wasBusy ? "Connection lost during SD recording. Check the Pocket and stop it there if necessary." : ""
        wifiConnected = false; wifiName = nil; wifiExposure = nil
        requestingTarget = false; wifiMessage = ""
        balance = nil; wifiReading = nil; exposureMode = nil
        changingSetting = false; settingMessage = ""
        expiry?.cancel(); tracking = nil; lastTrackingReport = ""
    }

    func handle(_ event: PocketLink.Event) {
        switch event {
        case .connected(let name):
            if [selectedName, expectedName].compactMap({ $0 }).contains(where: { $0.caseInsensitiveCompare(name) != .orderedSame }) {
                disconnectWiFi()
                wifiMessage = "Bluetooth and Wi-Fi cameras differ. Connect both to the same Pocket."
                return
            }
            expiry?.cancel(); tracking = nil; lastTrackingReport = ""
            wifiName = name; wifiConnected = true
            wifiMessage = "Checking DJI tracking status…"
        case .attitude(let value): wirelessPose = value
        case .picture(let image):
            onPicture?(image)
            decodedPictures += 1
            let size = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
            if previewSize != size { previewSize = size; previewMessage = "" }
        case .previewMessage(let detail):
            if previewSize != nil { previewSize = nil; onPicture?(nil) }
            if previewMessage != detail { previewMessage = detail }
        case .videoStatus(let status):
            if status == nil && cardBusy { sdMessage = "SD status unavailable. Check the Pocket." }
            if videoStatus?.mode != status?.mode, status != nil, videoStatus != nil {
                videoFormat = nil
                link?.refreshSettings()
            }
            if status?.state != videoStatus?.state, !sdPending, status != nil { sdMessage = "" }
            videoStatus = status
            takeAudio.receive(status, muted: pocketMic?.muted)
            if take.receive(status, enabled: autoImport) {
                do { try importLatest() } catch { importStatus = error.localizedDescription }
            }
        case .videoFormat(let format): videoFormat = format
        case .color(let value): color = value
        case .latestClip(let result):
            switch result {
            case .failure(let issue): downloading = false; importStatus = issue.localizedDescription
            case .success(let clip):
                let expectedSeconds = take.recordedSeconds
                let token = UUID()
                transferID = token
                importStatus = "Checking SD file size…"
                download = Task { @MainActor [weak self] in
                    do {
                        let path = try await clip.download(into: CardImport.folder) { [weak self] received, total in
                            guard let self, self.transferID == token else { return }
                            // Report whole percentage points to avoid rebuilding the
                            // viewfinder on every network write.
                            let percent = Int((Double(received) / Double(total) * 100).rounded(.down))
                            guard percent > (self.importPercent ?? -1), percent <= 100 else { return }
                            self.importPercent = percent
                            let size = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                            self.importStatus = received == total ? "Checking video…" : "Copying \(size) · \(percent)%"
                        }
                        guard !Task.isCancelled else { return }
                        self?.importedClip = path
                        self?.importStatus = clip.duration < expectedSeconds
                            ? "Latest MP4 saved (\(clip.duration) s of at least \(expectedSeconds) s). Check the card for earlier parts."
                            : "Original saved in Movies/OpenPocket/Imports."
                    } catch {
                        guard !Task.isCancelled else { return }
                        self?.importStatus = error.localizedDescription
                    }
                    self?.transferID = nil
                    self?.importPercent = nil
                    self?.downloading = false
                }
            }
        case .sdResult(let note, let confirmed):
            if !confirmed { take.disarmUnconfirmed() }
            sdPending = false; sdMessage = note
        case .tracking(let state):
            receivedTracking(state)
            let label = state == .idle ? "DJI reports idle" : "DJI reports a target"
            if wifiMessage != label { wifiMessage = label }
        case .selectionReply(let code):
            requestingTarget = false
            wifiMessage = code == 0 ? "Waiting for DJI confirmation…" : "Camera rejected the request (code \(code))."
        case .exposureMode(let mode):
            exposureMode = mode == 1 ? "Automatic" : mode == 4 ? "Manual" : nil
            if wifiExposure == nil { wifiExposure = exposureMode }
        case .channels(let value): channels = value
        case .mic(let value):
            pocketMic = value
            takeAudio.receive(videoStatus, muted: value?.muted)
        case .exposure(let reading):
            if wifiReading != reading { wifiReading = reading }
        case .whiteBalance(let value):
            balance = value
        case .lens(let current): lens = current
        case .focusMode(let mode): focusMode = mode
        case .meter(let current):
            if wirelessMeter != current { wirelessMeter = current }
        case .settingResult(let detail, let confirmed):
            pendingFocusMode = nil
            settingConfirmed = confirmed
            changingSetting = false
            settingMessage = detail
        case .failed(let reason):
            disconnectWiFi(); wifiMessage = reason
        }
    }

    func refreshSettings() {
        guard wifiConnected, !changingSetting else { return }
        balance = nil; exposureMode = nil; channels = nil; settingMessage = ""
        link?.refreshSettings()
    }

    func setZoom(_ factor: Double) throws { try adjustLens(zoom: factor) }
    func adjustLens(zoom: Double? = nil, focus: CGPoint? = nil) throws {
        guard let link, wifiConnected, !hasUSB else { throw PocketError("Use standalone Wi-Fi Video for lens control.") }
        try link.setLens(zoom: zoom, focus: focus)
        settingConfirmed = false; changingSetting = true
        settingMessage = "Waiting for Pocket lens…"
    }

    func apply(_ setting: CameraSetting) throws {
        guard let link, wifiConnected else { throw PocketError("Connect Wi-Fi control first.") }
        if case .focusMode = setting, !focusModeReady {
            throw PocketError("Use Video or USB Webcam with Wi-Fi. Stop tracking and wait for an autofocus report and any pending changes or transfer.")
        }
        try link.apply(setting)
        if case .focusMode(let mode) = setting { pendingFocusMode = mode }
        settingConfirmed = false
        changingSetting = true
        settingMessage = "Waiting for Pocket confirmation…"
    }

    func importLatest() throws {
        guard let link, wifiConnected, !downloading else { throw PocketError("Connect to the Pocket and wait for any active transfer.") }
        try link.requestLatestClip()
        downloading = true; importedClip = nil; importStatus = "Looking up latest clip…"
    }

    func recordOnCard(_ start: Bool) throws {
        guard !start || !downloading else { throw PocketError("Wait for the SD download to finish.") }
        guard let link, wifiConnected else { throw PocketError("Connect to the Pocket over Wi-Fi.") }
        try link.recordOnCard(start)
        if start { take.arm(enabled: autoImport) }
        sdPending = true
        sdMessage = start ? "Waiting for SD recording…" : "Waiting for the Pocket to finish writing…"
    }

    func aim(pan: Int, tilt: Int) throws {
        guard let link, wifiConnected, previewSize != nil else { throw PocketError("Wait for a live Pocket Wi-Fi preview.") }
        try link.aim(pan: pan, tilt: tilt)
    }

    func requestTarget(_ box: CGRect?) throws {
        guard let link, wifiConnected else { throw PocketError("Connect to the Pocket via Wi-Fi first.") }
        try link.select(box)
        requestingTarget = true
        wifiMessage = box == nil ? "Stopping tracking…" : "Requesting target…"
    }

    private func clearTracking() {
        canReadTracking = false; dataChannel = nil
        guard !wifiConnected else { return }
        lastTrackingReport = ""
        expiry?.cancel(); tracking = nil
    }
    func readTracking() {
        if wifiConnected { link?.readStatus(); return }
        guard let selected, let dataChannel, canReadTracking, selected.canSendWriteWithoutResponse else {
            message = "Bluetooth channel unavailable. Reconnect and try again."; return
        }
        selected.writeValue(TelemetryDecoder.trackingQuery, for: dataChannel, type: .withoutResponse)
        lastTrackingReport = "Requested status · No reply yet"
    }
    func receivedTracking(_ state: CameraTracking) {
        tracking = state
        let label: String
        switch state {
        case .idle: label = "Last DJI report · Idle"
        case .locked(nil): label = "Last DJI report · Locked, no box"
        case .locked(.some): label = "Last DJI report · Target coordinates"
        }
        if label != lastTrackingReport { lastTrackingReport = label }
        if case .locked = state { onTarget?() }
        expiry?.cancel()
        if wifiConnected, state == .idle || state == .locked(nil) { return }
        // The published ~15 Hz box stream stops when tracking ends. Expire
        // after a full missed update plus one interval for delivery jitter.
        expiry = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.0 / 15))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.tracking = nil
            if self.wifiConnected {
                self.wifiMessage = "No fresh coordinates. Checking DJI status…"
                if case .locked(.some) = state { self.link?.readStatus() }
            }
        }
    }
    private var manager: CBCentralManager?
    private var selected: CBPeripheral?
    private let service = CBUUID(string: "FFF0")
    private let receiveIDs = [CBUUID(string: "FFF4"), CBUUID(string: "FFF5")]
    private var decoders: [CBUUID: TelemetryDecoder] = [:]
    func scan() {
        active = true
        if let manager { centralManagerDidUpdateState(manager) }
        else { manager = CBCentralManager(delegate: self, queue: .main) }
    }
    func stop() {
        if joining != nil { disconnectWiFi() }
        selectedName = nil
        clearTracking()
        active = false; devices = []; message = ""; battery = nil; cameraState = nil; storage = nil; exposure = nil; decoders = [:]
        manager?.stopScan()
        if let selected { manager?.cancelPeripheralConnection(selected) }
        selected = nil
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard active else { return }
        guard central.state == .poweredOn else {
            clearTracking()
            selectedName = nil; battery = nil; cameraState = nil; storage = nil; exposure = nil; selected = nil; decoders = [:]
            message = central.state == .unauthorized ? "Allow Bluetooth in System Settings." : "Waiting for Bluetooth."
            return
        }
        message = "Looking for DJI cameras…"
        central.scanForPeripherals(withServices: nil)
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String:Any], rssi RSSI: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? ""
        guard active, selected == nil, ["osmo", "pocket", "dji"].contains(where: { name.lowercased().contains($0) }),
              !devices.contains(where: { $0.identifier == peripheral.identifier }) else { return }
        devices.append(peripheral)
        if let joining, peripheral.name == joining.name { connect(peripheral) }
    }
    func connect(_ device: CBPeripheral) {
        if let wifiName, device.name?.caseInsensitiveCompare(wifiName) != .orderedSame {
            message = "Select the same camera as Wi-Fi."; return
        }
        if let joining, device.name != joining.name { return }
        selected = device; selectedName = device.name; manager?.stopScan(); devices = []
        message = "Connecting…"
        manager?.connect(device)
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard selected === peripheral else { return }
        peripheral.delegate = self
        peripheral.discoverServices([service])
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard selected === peripheral else { return }
        stop(); message = error?.localizedDescription ?? "Connection failed."
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard selected === peripheral else { return }
        stop(); message = error?.localizedDescription ?? "Disconnected."
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard selected === peripheral else { return }
        guard let s = peripheral.services?.first(where: { $0.uuid == service }) else {
            message = error?.localizedDescription ?? "No DJI FFF0 service found."; return
        }
        peripheral.discoverCharacteristics(receiveIDs, for: s)
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard selected === peripheral else { return }
        let channels = service.characteristics?.filter { $0.properties.contains(.notify) || $0.properties.contains(.indicate) } ?? []
        guard !channels.isEmpty else { message = error?.localizedDescription ?? "No status notifications available."; return }
        for channel in channels { peripheral.setNotifyValue(true, for: channel) }
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard selected === peripheral else { return }
        if characteristic.uuid == CBUUID(string: "FFF5") {
            dataChannel = characteristic
            let name = peripheral.name?.lowercased().filter { $0.isLetter || $0.isNumber }
            canReadTracking = name?.contains("pocket3") == true && characteristic.isNotifying && characteristic.properties.contains(.writeWithoutResponse)
        }
        message = error?.localizedDescription ?? "Listening for status. Pairing may be required."
        pairIfReady()
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard selected === peripheral, error == nil, let data = characteristic.value else { return }
        // Pocket 3 sends pairing decisions on FFF4 even though we write via FFF5.
        joining?.receive(data)
        for item in decoders[characteristic.uuid, default: TelemetryDecoder()].receive(data) {
            message = "Last received status"
            switch item {
            case .tracking(let state): if !wifiConnected { receivedTracking(state) }
            case .battery(let level): battery = level
            case .recording(let value): cameraState = value ? "Recording on camera" : "Camera idle"
            case .storage(let info): storage = info
            case .exposure(let info): exposure = info
            case .transition: cameraState = "Camera switching state"
            }
        }
    }
}

final class CardImport: ObservableObject {
    @Published var importing = false
    @Published var message = ""
    @Published var volume = UserDefaults.standard.string(forKey: "cardUUID")
    private var observer: NSObjectProtocol?
    static let folder = URL.moviesDirectory.appending(path: "OpenPocket/Imports")
    private var destination: URL { Self.folder }
    func observeMounts() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification,
            object: nil, queue: .main) { [weak self] notification in
                guard let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
                self?.mounted(url)
            }
        if volume != nil {
            for url in FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeUUIDStringKey],
                                                            options: [.skipHiddenVolumes]) ?? [] { mounted(url) }
        }
    }
    deinit { if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) } }
    private func mounted(_ url: URL) {
        guard let volume, let id = try? url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString, id == volume else { return }
        run(url)
    }
    func forget() { volume = nil; UserDefaults.standard.removeObject(forKey: "cardUUID") }
    func choose(auto: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.prompt = auto ? "Remember card and import" : "Import"
        panel.message = auto ? "Choose the mounted card root containing DCIM." : "Choose the card root or DCIM folder."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if auto {
            guard let props = try? url.resourceValues(forKeys: [.isVolumeKey,.volumeUUIDStringKey,.volumeIsRemovableKey,.volumeIsLocalKey]),
                  props.isVolume == true, props.volumeIsRemovable == true, props.volumeIsLocal == true,
                  let id = props.volumeUUIDString, FileManager.default.fileExists(atPath: url.appending(path: "DCIM").path)
            else { message = "Select the root of a removable local card with a UUID and DCIM folder."; return }
            volume = id; UserDefaults.standard.set(id, forKey: "cardUUID")
        }
        run(url)
    }
    var hasImports: Bool { FileManager.default.fileExists(atPath: destination.path) }
    func reveal() { NSWorkspace.shared.open(destination) }
    func chooseAudio() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.message = "Choose the Mic 2 recordings folder. Only WAV files will be copied."
        panel.prompt = "Import WAV files"
        if panel.runModal() == .OK, let url = panel.url { run(url, microphone: true) }
    }
    private func run(_ source: URL, microphone: Bool = false) {
        guard !importing else { return }
        importing = true; message = "Checking footage…"
        let target = destination
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try FootageImport.copy(from: source, to: target, microphone: microphone) }
            DispatchQueue.main.async {
                self.importing = false
                do { self.message = "Imported \(try result.get().count) new files to Movies/OpenPocket/Imports." }
                catch { self.message = error.localizedDescription }
            }
        }
    }
}

struct AccessorySections: View {
    @ObservedObject var card: CardImport
    @ObservedObject var receiver: StatusReceiver
    var body: some View {
        Section("Card footage") {
            Button("Import Mic 2 WAV files…", action: card.chooseAudio)
            Button("Import from DCIM…") { card.choose(auto: false) }
            if card.volume != nil { Button("Stop automatic import") { card.forget() } }
            else { Button("Import on card mount…") { card.choose(auto: true) } }
            if !card.message.isEmpty { Text(card.message).font(.caption) }
            if card.hasImports { Button("Show imports") { card.reveal() } }
        }.disabled(card.importing)
        Section("Bluetooth status · experimental") {
            WirelessControls(receiver: receiver)
        }
    }
}

struct WirelessControls: View {
    @ObservedObject var receiver: StatusReceiver
    var body: some View {
        Group {
            if receiver.active {
                ForEach(receiver.devices, id: \.identifier) { device in
                    Button(device.name ?? device.identifier.uuidString) { receiver.connect(device) }
                }
                if let level = receiver.battery { Text("Battery \(level)%") }
                if let status = receiver.cameraState { Text(status) }
                if let exposure = receiver.exposure {
                    Text("Last BLE exposure · ISO \(exposure.iso) · \(exposure.shutterLabel)")
                }
                if let storage = receiver.storage {
                    Text("Camera SD · \(storage.freeMiB) MiB free · \(storage.seconds) s remaining")
                }
                if receiver.canReadTracking && !receiver.wifiConnected {
                    Button("Read tracking status", action: receiver.readTracking)
                }
                if !receiver.lastTrackingReport.isEmpty { Text(receiver.lastTrackingReport).font(.caption) }
                Button("Disconnect") { receiver.stop() }
            } else { Button("Find nearby cameras") { receiver.scan() } }
            if !receiver.message.isEmpty { Text(receiver.message).font(.caption) }
        }
    }
}
