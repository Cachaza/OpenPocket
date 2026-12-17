import AppKit
import CoreImage
import PocketKit
import PocketMCP

struct RemoteChange {
    let id = UUID()
    let date = Date()
    let pane: Pane
    let label: String
}

extension Studio {
    func enableMCP(_ enabled: Bool) {
        do {
            port = enabled ? try LocalPort { [weak self] name, args in
                guard let self, self.port != nil else { throw CommandError("Local MCP is off.") }
                return try self.performCommand(name, args)
            } : nil
            UserDefaults.standard.set(enabled, forKey: "localMCP")
            if !enabled { allowRemoteSharing = false }
            remoteChange = nil
            activity.removeAll()
        } catch { self.error = error.localizedDescription }
    }

    private var currentMCPFrame: PreviewFrame? {
        guard shareMCPFrames else { return nil }
        if live { return media.pipeline.freshFrame(for: .usb) }
        guard receiver.wifiConnected, receiver.previewSize != nil else { return nil }
        return media.pipeline.freshFrame(for: .wifi)
    }

    private func readFrame() throws -> Object {
        guard shareMCPFrames else {
            throw CommandError("Open the terminal icon in OpenPocket and enable Share preview frames under Local MCP.")
        }
        guard let frame = currentMCPFrame else {
            throw CommandError("No current preview frame. Wait for live USB or Wi-Fi video and check frameReady.")
        }
        let jpeg = try media.pipeline.previewJPEG(frame)
        let width = Int(jpeg.size.width.rounded()), height = Int(jpeg.size.height.rounded())
        let change = RemoteChange(pane: .frame, label: "Shared preview · \(width) × \(height)")
        remoteChange = change
        activity.append(change)
        return ["jpeg": jpeg.data.base64EncodedString(), "width": width, "height": height,
                "source": frame.source.rawValue, "frameID": frame.id, "rotation": frame.rotation, "mirror": frame.mirror]
    }

    private func snapshot() -> Object {
        func coordinates(_ p: Pose) -> [String:Int] { ["pan":p.pan,"tilt":p.tilt,"zoom":p.zoom] }
        var result: Object = [
            "live":live, "status":status, "error":error.isEmpty ? framingIssue : error, "codec":codec.rawValue, "fps":fps,
            "recording":recording,"paused":paused,"busy":busy,"countdown":countdown,"seconds":seconds,
            "finalizing":finalizing,"drops":dropped,"lastTake":summary,
            "input":inputName, "inputs":["Video only"] + mics.map(PocketAudio.name),
            "automaticMic":autoMic, "macMuted":mix.muted, "macLevel":mix.level, "audioRouteNote":routeNote,
            "audioSignal":meter.levels?.hasSignal as Any? ?? NSNull(),
            "clipping":clipping,"peaking":peaking, "rotation":look.turns*90, "mirror":look.mirror,
            "tracking":receiver.trackingLabel, "cameraControl":rig.cameraControl,
            "motion":rig.motion != nil, "transitionSeconds":rig.transitionSeconds,
            "readyToSave":rig.readyToSave && live,"controlNote":rig.note,
            "handCue":handLabel,
            "style":profileName,"profiles":FilmStyle.allCases.map(\.rawValue) + profiles.map(\.lastPathComponent),
            "lastTrackingReport":receiver.lastTrackingReport,"strength":look.intensity,"compareOriginal":look.compareOriginal,
            "positions":(rig.book?.shots ?? []).map { ["id":$0.id.uuidString,"name":$0.name] },
            "keyframes":rig.sequence.map { $0.id.uuidString },
            "look":["exposure":look.exposure,"temperature":look.temperature,"contrast":look.contrast,
                    "saturation":look.saturation,"shadows":look.shadows,"highlights":look.highlights,
                    "vibrance":look.vibrance,"bake":look.bake] as Object
        ]
        result["frameSharing"] = shareMCPFrames
        result["frameReady"] = currentMCPFrame != nil
        result["histogram"] = histogram
        result["monitorAudio"] = listening
        result["radial"] = look.radial
        result["savedRadial"] = savedCorrection
        result["lensCalibrationAvailable"] = media.pipeline.warp != nil && calibrationKey != nil
        result["autoFrameReady"] = canAutoFrame && !rig.cameraControl
        result["autoFrameBusy"] = autoFrameTask != nil
        result["autoFrameStatus"] = autoFrameStatus
        result["virtualCamera"] = destination.rawValue
        result["virtualSharing"] = sharing
        result["virtualPending"] = sharePending
        result["virtualStartAllowed"] = allowRemoteSharing
        result["nearbyPockets"] = receiver.nearby
        result["bluetoothCamera"] = receiver.selectedName
        result["bluetoothStatus"] = receiver.message
        result["wifiCamera"] = receiver.wifiName
        result["wifiConnecting"] = receiver.wifiActive && !receiver.wifiConnected
        result["autoJoin"] = receiver.autoJoin
        result["cameraMicMuted"] = receiver.pocketMic?.muted
        result["sdFirstMuteSecond"] = receiver.takeAudio.firstMute
        result["cameraMicGainRangeDB"] = [CameraSetting.gainRange.lowerBound,CameraSetting.gainRange.upperBound]
        result["cameraMicGainDB"] = receiver.pocketMic?.gain
        result["cameraChannels"] = receiver.channels?.label
        result["cameraISOChoices"] = CameraSetting.sensitivities
        let rate = live ? fps : receiver.videoFormat?.fps
        result["cameraShutterDenominators"] = rate.map { rate in CameraSetting.shutterSpeeds.filter { $0 >= rate } } ?? []
        if receiver.videoStatus?.isVideo == true, let pose = receiver.wirelessPose {
            result["wirelessPanDegrees"] = Double(pose.pan)/10
            result["wirelessTiltDegrees"] = Double(pose.tilt)/10
            result["wirelessAimReady"] = !wirelessScenes.busy && pose.canAim && !rig.cameraControl && receiver.trackingLabel == "idle"
                && !receiver.requestingTarget && receiver.previewSize != nil && !live
        }
        result["wirelessPreview"] = receiver.previewSize != nil
        result["wirelessFrames"] = receiver.decodedPictures
        result["wirelessWidth"] = receiver.previewSize.map { Int($0.width) }
        result["wirelessHeight"] = receiver.previewSize.map { Int($0.height) }
        result["wirelessStatus"] = receiver.previewMessage
        result["cameraModeCode"] = receiver.videoStatus?.mode
        result["standaloneVideo"] = receiver.videoStatus?.isVideo == true
        result["cameraVideoFormat"] = receiver.videoFormat?.name
        result["cameraFPS"] = receiver.videoFormat?.fps
        result["cameraColorProfile"] = receiver.color?.label
        result["sdState"] = receiver.videoStatus?.isVideo == true ? receiver.videoStatus?.state.label : nil
        result["sdSeconds"] = receiver.videoStatus?.elapsed
        result["sdWriting"] = receiver.videoStatus?.writing
        result["sdPending"] = receiver.sdPending
        result["sdStatus"] = receiver.sdMessage
        if !live, receiver.wifiConnected { result["status"] = receiver.previewSize == nil ? "Pocket Wi-Fi" : "Wireless preview" }
        result["importing"] = receiver.downloading
        result["importPercent"] = receiver.importPercent
        result["importStatus"] = receiver.importStatus
        result["importedClip"] = receiver.importedClip?.lastPathComponent
        result["sdCanStart"] = !wirelessScenes.busy && !receiver.downloading && receiver.videoStatus?.canStart == true && !receiver.sdPending && !receiver.changingSetting && !locked
        result["wifiControl"] = receiver.wifiConnected
        result["wifiStatus"] = receiver.wifiMessage
        result["cameraExposureMode"] = receiver.exposureMode
        result["cameraEVThirds"] = receiver.wifiReading?.compensationThirds
        result["cameraSettingPending"] = receiver.changingSetting
        result["cameraSettingStatus"] = receiver.settingMessage
        result["cameraManualKelvin"] = receiver.balance?.manualKelvin
        result["wifiExposureAtConnection"] = receiver.wifiExposure
        if case .locked(.some(let b)) = receiver.tracking {
            result["cameraTarget"] = ["x": b.minX, "y": b.minY, "width": b.width, "height": b.height]
        }
        if micID == PocketAudio.route { result["pocketMixEstimate"] = pocketMix.rawValue }
        if let p = rig.pose { result["measured"] = coordinates(p) }
        if let p = rig.target { result["target"] = coordinates(p) }
        if let limits = rig.limits {
            result["limits"] = ["min":coordinates(limits.min),"max":coordinates(limits.max),"step":coordinates(limits.step)]
        }
        result["shutterSeconds"] = receiver.wifiReading?.shutterSeconds ?? readings?.shutter
        result["iso"] = receiver.wifiReading.map { Int($0.iso) } ?? readings?.iso
        result["aperture"] = readings?.aperture
        result["whiteBalanceMode"] = receiver.balance.map { $0.automatic ? "Auto" : "Manual" } ?? readings?.whiteBalance
        result["gestureControls"] = look.gestures
        let storage = receiver.wifiConnected ? receiver.videoStatus?.storage : receiver.storage
        result["cameraStorageMiB"] = storage?.freeMiB
        result["cameraRemainingSeconds"] = storage?.seconds
        result["remainingSecondsEstimate"] = remainingSeconds
        result["lastBluetoothISO"] = receiver.exposure?.iso
        result["lastBluetoothShutterSeconds"] = receiver.exposure?.shutterSeconds
        result["batteryPercent"] = receiver.battery
        result["cameraRecordingState"] = receiver.wifiConnected ? result["sdState"] : receiver.cameraState
        wirelessScenes.addStatus(to: &result)
        result["wirelessZoom"] = receiver.wirelessZoom
        result["focusMode"] = receiver.focusMode?.rawValue
        result["focusModeAvailable"] = receiver.wifiConnected && receiver.focusMode != nil
        result["focusModeReady"] = receiver.focusModeReady && !wirelessScenes.busy
        result["focusModePending"] = receiver.pendingFocusMode != nil
        result["requestedFocusMode"] = receiver.pendingFocusMode?.rawValue
        if let range = receiver.zoomRange { result["wirelessZoomRange"] = [range.lowerBound,range.upperBound] }
        result["wirelessLensReady"] = !live && receiver.videoStatus?.isVideo == true && receiver.previewSize != nil
            && receiver.lens != nil && receiver.trackingLabel == "idle" && !receiver.changingSetting
            && !receiver.requestingTarget && !wirelessScenes.busy && !receiver.sdPending
        if let meter = receiver.wirelessMeter {
            result["wirelessAudio"] = ["level":meter.level,"scale":meter.scale,"unit":"camera indicator"] as Object
        }
        result["autoImport"] = receiver.autoImport
        result["autoLogLUT"] = logProfile
        result["importedLUTs"] = profiles.map(\.lastPathComponent)
        result["autoLogActive"] = !live && receiver.previewSize != nil && receiver.color == .dLogM && logProfile != nil && !look.compareOriginal
        return result
    }

    // One entry for local requests on the GUI run loop. All asynchronous
    // operations return current state, never an invented future reading.
    func performCommand(_ name: String, _ args: Object) throws -> Object {
        try Tool.validate(name, args)
        if name == "get_frame" { return try readFrame() }
        if name == "status" { return snapshot() }
        if Discovery.readers.contains(name) { return Discovery.read(name, status: snapshot()) }
        if autoFrameTask != nil && !["auto_frame","virtual_camera","protect_gimbal"].contains(name) {
            throw CommandError("Wait for auto framing or use auto_frame cancel first.")
        }
        if wirelessScenes.busy && (["camera_setting","wireless_lens","wireless_aim","wireless_restore","recall_wireless_scene"].contains(name)
            || (name == "sd_record" && args["action"] as? String == "start")) {
            throw CommandError("Finish or stop the wireless preset first.")
        }
        var pane = Pane.frame
        var message = ""
        func requirePosition() throws -> Pose {
            guard !rig.cameraControl else { throw CommandError("The Pocket owns the gimbal. Stop ActiveTrack on the camera and resume manual control in OpenPocket.") }
            guard live, rig.inRange, let p = rig.pose else { throw CommandError("Wait for a live Pocket and an in-range pose.") }
            return p
        }
        func shot(_ id: String) throws -> Shot {
            guard let item = rig.book?.shots.first(where: { $0.id == UUID(uuidString: id) }) else {
                throw CommandError("Unknown position. Use a saved ID from status.")
            }
            return item
        }
        switch name {
        case "auto_frame":
            if args["action"] as? String == "cancel" {
                autoFrameTask?.cancel()
                message = "Cancel auto frame"
            } else {
                guard !rig.cameraControl else { throw CommandError("Choose Manual or Aim locally before remote framing.") }
                try startAutoFrame()
                message = "Requested one-shot DJI framing"
            }
        case "virtual_camera":
            let start = args["action"] as? String == "start"
            guard !start || allowRemoteSharing else {
                throw CommandError("Enable Allow virtual camera start this session in Local MCP first.")
            }
            try shareCamera(start)
            pane = .capture
            message = start ? "Requested virtual camera sharing" : "Stop virtual camera"
        case "calibrate_lens":
            let k: Double
            let save = args["action"] as? String == "chart"
            if save {
                guard let image = media.pipeline.freshOriginal(for: live ? .usb : .wifi) else {
                    throw CommandError("Wait for a live preview and position the black/white chart.")
                }
                k = try LensCalibration.fit(LensCalibration.measure(image, context: media.pipeline.context), size: image.extent.size)
            } else {
                guard let savedCorrection else { throw CommandError("No calibration saved for this camera, format and zoom.") }
                k = savedCorrection
            }
            try applyCalibration(k, save: save)
            message = "Applied lens calibration"
            pane = .look
        case "save_wireless_scene", "recall_wireless_scene", "stop_wireless_scene":
            message = try wirelessScenes.command(name,args)
        case "wireless_restore":
            try wirelessScenes.setAutomatic(args["enabled"] as! Bool)
            message = wirelessScenes.status
        case "monitor_dlog_m":
            if let profile = args["profile"] as? String {
                guard let file = profiles.first(where: { $0.lastPathComponent == profile }) else {
                    throw CommandError("Choose a filename from importedLUTs. Import a conversion in Adjust first.")
                }
                try setLogProfile(file)
            } else { try setLogProfile(nil) }
            pane = .look
            message = "D-Log M monitor · " + (logProfile ?? "Off")
        case "auto_import":
            guard !receiver.cardBusy else { throw CommandError("Change automatic import between takes.") }
            receiver.autoImport = args["enabled"] as! Bool
            message = receiver.autoImport ? "Automatic SD import on" : "Automatic SD import off"
        case "wireless_lens":
            if let raw = args["focusMode"] as? String {
                guard let mode = PocketFocusMode(rawValue: raw) else { throw CommandError("Choose AF-S or AF-C.") }
                pane = .look
                if receiver.focusMode == mode && receiver.pendingFocusMode == nil {
                    message = "Pocket already reports \(raw)"
                } else {
                    try receiver.apply(.focusMode(mode))
                    message = "Requested Pocket focus · \(raw)"
                }
            } else if let value = args["zoom"] as? NSNumber {
                try changeLens(zoom: value.doubleValue)
                message = "Requested Pocket zoom"
            } else {
                let x = (args["x"] as! NSNumber).doubleValue, y = (args["y"] as! NSNumber).doubleValue
                try changeLens(focus: CGPoint(x:x,y:y))
                message = "Requested focus point"
            }
        case "aim":
            var p = try requirePosition()
            if let value = args["pan"] as? Int { p.pan = value }
            if let value = args["tilt"] as? Int { p.tilt = value }
            if let value = args["zoom"] as? Int { p.zoom = value }
            try rig.limits?.validate(p)
            rig.manual(p)
            message = "Aim requested · pan \(p.pan), tilt \(p.tilt), zoom \(p.zoom)"
        case "stop_motion":
            rig.stopAutomation(); message = "Stopped gimbal commands"
        case "save_position":
            _ = try requirePosition()
            guard rig.readyToSave else { throw CommandError("Wait for the camera to settle and turn off tracking.") }
            let count = rig.book?.shots.count
            let title = args["name"] as! String
            rig.save(title, thumbnail: try media.pipeline.thumbnail(width: StudioLayout.tile * 2))
            guard count != rig.book?.shots.count else { throw CommandError(rig.note) }
            message = "Saved position · \(title)"
        case "recall_position":
            _ = try requirePosition()
            let item = try shot(args["id"] as! String)
            guard rig.transitionSeconds.isFinite, rig.transitionSeconds >= 0 else { throw CommandError("Choose zero or positive recall seconds.") }
            rig.recall(item); message = "Recall requested · \(item.name)"
        case "transition":
            let seconds = (args["seconds"] as! NSNumber).doubleValue
            guard seconds >= 0 else { throw CommandError("Received \(seconds) s. Use zero for instant recall or a positive duration.") }
            rig.transitionSeconds = seconds; message = "Recall duration · \(seconds) s"
        case "keyframes":
            let p = try requirePosition()
            let seconds = (args["secondsPerLeg"] as! NSNumber).doubleValue
            let shots = try (args["ids"] as! [String]).map(shot)
            _ = try Motion(frames: [p] + shots.map(\.pose), secondsPerLeg: seconds)
            rig.sequence = shots; rig.legSeconds = seconds; rig.run(seconds: seconds)
            message = "Move requested · \(shots.count) keyframes"
        case "dji_connection":
            let action = args["action"] as! String
            switch action {
            case "scan":
                guard receiver.selectedName == nil else { throw CommandError("Disconnect Bluetooth before a new scan.") }
                receiver.scan()
            case "stopBluetooth": receiver.stop()
            case "connect", "join", "bluetooth":
                if action == "bluetooth" {
                    guard receiver.selectedName == nil, let name = args["camera"] as? String,
                          receiver.nearby.filter({ $0 == name }).count == 1,
                          let device = receiver.devices.first(where: { $0.name == name }) else {
                        throw CommandError("Scan and select one unique camera from nearbyPockets.")
                    }
                    receiver.connect(device)
                } else {
                    guard !receiver.wifiActive else { throw CommandError("Disconnect existing Wi-Fi control first.") }
                    if action == "connect" { receiver.connectWiFi() }
                    else {
                        guard let name = args["camera"] as? String ?? receiver.selectedName ?? receiver.remembered,
                              name.lowercased().hasPrefix("osmopocket3-"),
                              name == receiver.remembered || name == receiver.selectedName || receiver.nearby.filter({ $0 == name }).count == 1
                        else { throw CommandError("Scan and choose a unique Pocket name from nearbyPockets first.") }
                        receiver.joinWiFi(name)
                    }
                }
            case "remember":
                guard live, receiver.wifiConnected else { throw CommandError("Connect the Pocket over USB and Wi-Fi first.") }
                receiver.rememberWiFi(true)
            case "forget": receiver.rememberWiFi(false)
            case "disconnect":
                guard !receiver.cardBusy else { throw CommandError("Stop SD recording and wait for idle before disconnecting.") }
                receiver.disconnectWiFi()
            default: throw CommandError("Unknown Pocket connection action.")
            }
            pane = .look
            message = "Pocket connection · " + action
        case "camera_setting":
            guard receiver.wifiConnected, live || receiver.videoStatus?.isVideo == true else { throw CommandError("Connect Pocket Wi-Fi and select Video or USB Webcam mode first.") }
            pane = live ? .look : .capture
            if let k = args["kelvin"] as? Int { try receiver.apply(.whiteBalance(kelvin: k)) }
            else if let thirds = args["evThirds"] as? Int { try receiver.apply(.compensation(thirds: thirds)) }
            else if let mode = args["exposureMode"] as? String { try receiver.apply(.manualExposure(mode == "Manual")) }
            else if let name = args["colorProfile"] as? String, let profile = PocketColor.allCases.first(where: { $0.label == name }) {
                try receiver.apply(.color(profile))
            } else if let iso = args["iso"] as? Int { try receiver.apply(.iso(iso)) }
            else if let n = args["shutterDenominator"] as? Int {
                guard let fps = live ? fps : receiver.videoFormat?.fps else { throw CommandError("Refresh the camera video format first.") }
                guard n >= fps else { throw CommandError("Received denominator \(n). Use at least \(fps) for \(fps) fps.") }
                try receiver.apply(.shutter(n))
            } else if let value = args["channels"] as? String {
                try receiver.apply(.channels(value == "Mono" ? .mono : .stereo)); pane = .capture
            } else if let muted = args["micMuted"] as? Bool {
                try receiver.apply(.micMuted(muted)); pane = .capture
            } else if let db = args["micGainDB"] as? Int {
                try receiver.apply(.micGain(db)); pane = .capture
            } else if args["action"] as? String == "autoWhiteBalance" { try receiver.apply(.automaticWhiteBalance) }
            else {
                guard !receiver.changingSetting else { throw CommandError("Wait for the camera to confirm the previous change.") }
                receiver.refreshSettings()
            }
            message = "Requested Pocket setting · " + (args["action"] as? String ?? args.keys.first!)
        case "wireless_aim":
            guard let pose = receiver.wirelessPose else { throw CommandError("Wait for wireless gimbal readings.") }
            func tenths(_ key: String, _ previous: Int) throws -> Int {
                guard let value = (args[key] as? NSNumber)?.doubleValue else { return previous }
                guard let raw = Int(exactly: (value*10).rounded()) else {
                    throw CommandError("Received \(value)°. Use pan −48…58° or tilt −44…70°.")
                }
                return raw
            }
            try aimWireless(pan: tenths("panDegrees", pose.pan), tilt: tenths("tiltDegrees", pose.tilt))
            message = "Requested wireless aim"
        case "dji_tracking":
            switch args["action"] as? String {
            case "connect":
                guard live, !receiver.wifiActive else { throw CommandError("Wait for USB preview and disconnect any existing Wi-Fi session first.") }
                receiver.connectWiFi(); message = "Connecting to Pocket Wi-Fi"
            case "select":
                func number(_ key: String) -> Double { (args[key] as! NSNumber).doubleValue }
                let rect = CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
                guard rect.size.width >= 0.09, rect.size.height >= 0.09, rect.minX >= 0, rect.minY >= 0,
                      rect.maxX <= 1, rect.maxY <= 1 else {
                    throw CommandError("Received \(rect). Keep the rectangle inside 0…1 with at least 0.09 per side.")
                }
                try selectTarget(rect); message = "Requested DJI target"
            case "center":
                try selectTarget(ControlInput.centerTarget); message = "Requested DJI center tracking"
            case "stop":
                try selectTarget(nil); message = "Requested DJI tracking stop"
            case "check":
                guard receiver.wifiConnected else { throw CommandError("Connect Wi-Fi control first.") }
                receiver.readTracking(); message = "Requested DJI status"
            default: throw CommandError("Choose connect, center, check or stop.")
            }
        case "protect_gimbal":
            autoFrameTask?.cancel()
            setCameraControl(true)
            message = "Gimbal left to Pocket · Start ActiveTrack on its screen"
        case "microphone":
            if args["monitor"] != nil && (args["input"] != nil || args["automatic"] != nil) {
                throw CommandError("Change the input before enabling monitoring in a separate call.")
            }
            if args["monitor"] as? Bool == true, selectedMic == nil { throw CommandError("Select a microphone first.") }
            let level = (args["level"] as? NSNumber)?.doubleValue
            if let level, !(0...1).contains(level) { throw CommandError("Mac level is 0 through 1. Received \(level). Choose 1 for the original signal.") }
            if args["input"] != nil || args["automatic"] != nil {
                guard !locked else { throw CommandError("Change the input or auto-switch setting between takes.") }
                guard args["input"] == nil || args["automatic"] == nil else {
                    throw CommandError("Set automatic switching and manual input in separate calls.")
                }
            }
            if let input = args["input"] as? String {
                if input == "Video only" { selectMic("") }
                else {
                    let matches = mics.filter { PocketAudio.name($0) == input }
                    guard matches.count == 1, let mic = matches.first else {
                        throw CommandError("Choose one unique input name from status or use the Mac input picker.")
                    }
                    selectMic(PocketAudio.id(mic))
                }
            }
            if let enabled = args["automatic"] as? Bool { automaticMic(enabled) }
            var value = mix
            if let level { value.level = Float(level) }
            if let muted = args["muted"] as? Bool { value.muted = muted }
            mix = value
            if let enabled = args["monitor"] as? Bool { listening = enabled }
            pane = .capture
            message = "Audio · " + inputName + (mix.scale == 0 ? " · Muted" : "")
        case "import_latest":
            try receiver.importLatest()
            pane = .capture
            message = "Requested latest SD clip"
        case "sd_record":
            let start = args["action"] as? String == "start"
            guard !start || !locked else { throw CommandError("Finish the Mac take before starting SD recording.") }
            try receiver.recordOnCard(start)
            pane = .capture
            message = start ? "Requested SD recording" : "Requested SD stop"
        case "record":
            let action = args["action"] as! String
            switch action {
            case "start" where live && !locked && audioReady && !confirmSilence && recordDelay >= 0:
                guard micID.isEmpty || mix.scale > 0 else {
                    throw CommandError("Mac recording is muted or at zero. Unmute or increase the level before starting.")
                }
                guard micID.isEmpty || meter.levels?.hasSignal == true else {
                    throw CommandError("Digital silence. Unmute the Pocket first, then check the microphone or explicitly select Video only in Capture.")
                }
                record()
                guard locked else { throw CommandError(error) }
            case "stop" where recording: stopRecording()
            case "pause" where recording && !paused, "resume" where recording && paused: togglePause()
            case "cancel_countdown" where countdown > 0: cancelCountdown()
            default: throw CommandError("Cannot \(action) in the current state. Check status and the audio input.")
            }
            pane = .capture; message = "Mac recording · \(action) requested"
        case "codec":
            guard !locked, let newCodec = MovieCodec(rawValue: args["value"] as! String) else {
                throw CommandError("Select an available codec while idle.")
            }
            codec = newCodec; pane = .capture; message = "Codec · \(codec.rawValue)"
        case "preview":
            if args["clipping"] as? Bool == true && media.pipeline.clipping == nil {
                throw CommandError("Clipping requires Metal dynamic libraries on this Mac.")
            }
            if let enabled = args["histogram"] as? Bool { histogram = enabled }
            if let degrees = args["rotation"] as? Int {
                look.turns = degrees / 90
                UserDefaults.standard.set(look.turns, forKey:"turns")
            }
            if let mirror = args["mirror"] as? Bool, mirror != look.mirror { self.mirror() }
            if let enabled = args["peaking"] as? Bool { peaking = enabled }
            if let enabled = args["clipping"] as? Bool { clipping = enabled }
            pane = .look
            message = "Monitor · \(look.turns*90)°" + (look.mirror ? " mirrored" : "") +
                (peaking ? " · Peaking" : "") + (clipping ? " · Clipping" : "")
        case "look":
            var value = look
            if args["reset"] as? Bool == true { value.resetAdjustments() }
            if let number = args["radial"] as? NSNumber {
                guard media.pipeline.warp != nil else { throw CommandError("Radial correction needs Metal dynamic libraries.") }
                guard LensCalibration.limits.contains(number.doubleValue) else {
                    throw CommandError("Received radial \(number). Choose −1/3 through +1/3.")
                }
                value.radial = number.doubleValue
            }
            if let bake = args["bake"] as? Bool {
                guard live || !receiver.wifiConnected else { throw CommandError("Looks affect the wireless preview only. Set the SD colour profile with camera_setting.") }
                guard !locked else { throw CommandError("Change recording effects between takes.") }
                value.bake = bake
            }
            let controls: [(String,WritableKeyPath<Look,Double>,String,String)] = [
                ("exposure",\.exposure,"CIExposureAdjust",kCIInputEVKey),
                ("temperature",\.temperature,"",""),
                ("saturation",\.saturation,"CIColorControls",kCIInputSaturationKey),
                ("contrast",\.contrast,"CIColorControls",kCIInputContrastKey),
                ("vibrance",\.vibrance,"CIVibrance",kCIInputAmountKey),
                ("shadows",\.shadows,"CIHighlightShadowAdjust","inputShadowAmount"),
                ("highlights",\.highlights,"CIHighlightShadowAdjust","inputHighlightAmount")]
            for (key,path,filter,property) in controls {
                guard let number = args[key] as? NSNumber else { continue }
                let range: ClosedRange<Double>
                if key == "temperature" { range = 2000...10000 }
                else if let allowed = Look.sliderRange(filter, property) { range = allowed }
                else { throw CommandError("No Core Image range for \(key).") }
                guard range.contains(number.doubleValue) else {
                    throw CommandError("Received \(key) \(number). Choose a value in \(range).")
                }
                value[keyPath:path] = number.doubleValue
            }
            if let strength = args["strength"] as? NSNumber {
                guard (0...1).contains(strength.doubleValue) else {
                    throw CommandError("Received strength \(strength). Choose a fraction from 0 to 1.")
                }
                value.intensity = strength.doubleValue
            }
            if let profile = args["profile"] as? String {
                if let style = FilmStyle(rawValue: profile) {
                    value.style = style; value.cube = nil; lutName = nil
                } else if let file = profiles.first(where: { $0.lastPathComponent == profile }) {
                    value.cube = try ProfileLibrary.decode(file)
                    value.style = .original; lutName = profile
                } else { throw CommandError("Unknown profile. Choose a name from status.profiles.") }
                UserDefaults.standard.set(profile, forKey: "profile")
                value.compareOriginal = false
            }
            if let compare = args["compareOriginal"] as? Bool { value.compareOriginal = compare }
            look = value; pane = .look; message = "Look · " + args.keys.sorted().joined(separator:", ")
        default: throw CommandError("Unsupported command.")
        }
        let change = RemoteChange(pane:pane, label:message)
        remoteChange = change
        activity.append(change)
        var state = snapshot()
        state["request"] = message
        return state
    }
}

extension Look {
    static func sliderRange(_ filter: String, _ key: String) -> ClosedRange<Double>? {
        guard let info = CIFilter(name: filter)?.attributes[key] as? [String:Any],
              let low = info[kCIAttributeSliderMin] as? NSNumber,
              let high = info[kCIAttributeSliderMax] as? NSNumber else { return nil }
        return low.doubleValue...high.doubleValue
    }
}
