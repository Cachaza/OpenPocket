import Foundation

/// Shared between the stdio handshake, tool descriptions and local setup sheet.
public enum Discovery {
    public static let instructions = """
    OpenPocket controls a physical DJI Pocket 3 through the running Mac app. Start with get_capabilities, get_diagnostics and status. Read get_workflows for recipes. For USB use aim (arcseconds), save_position and record (Mac). For standalone Video use wireless_aim (degrees), wireless_lens for zoom or a focus point, wireless scenes and sd_record (camera). With Wi-Fi in either mode, read get_camera_settings.focusMode and use wireless_lens for AF-S or AF-C when focusModeReady. dji_tracking moves the camera and camera_setting changes real settings. Verify gimbal clearance, recording destination and user intent first. Calls report requests. Check subsequent status for confirmation before proceeding or retrying. Never infer tracking from cameraControl or silence from missing audio. Only get_frame returns a JPEG of the live preview. Check frameSharing and frameReady first. Do not send images elsewhere without user consent. No audio or credentials are provided. Disconnect does not stop recording or tracking.
    """
    public static let readers: Set<String> = ["status","get_frame","get_capabilities","get_camera_settings","get_workflows","get_diagnostics"]
    public static func configuration(helper: URL) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: ["mcpServers":["openpocket":["command":helper.path]]],
                                              options: [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    public static func prompt(helper: URL) throws -> String {
        """
        Configure the local OpenPocket stdio MCP server in this client using its supported configuration mechanism. Merge this entry without replacing other servers. The absolute executable path is a single command with no arguments. Verify the file exists and do not install packages or start a network service. Reconnect and list tools, then call get_capabilities and get_diagnostics only. Report access errors. Do not record, move the camera, join networks, change settings or share status externally.

        \(try configuration(helper: helper))
        """
    }
    public static func read(_ name: String, status s: Object) -> Object {
        func yes(_ key: String) -> Bool { s[key] as? Bool == true }
        func fields(_ names: String...) -> Object { s.filter { names.contains($0.key) } }
        let usb = yes("live"), wifi = yes("wifiControl")
        let standalone = !usb && wifi && yes("standaloneVideo")
        switch name {
        case "get_capabilities":
            var info = fields("frameSharing","frameReady","live","wifiControl","standaloneVideo","wirelessPreview","wirelessAimReady",
                "autoFrameReady","autoFrameBusy","virtualCamera","virtualSharing","virtualPending","virtualStartAllowed","lensCalibrationAvailable","savedRadial",
                "wirelessCanSave","wirelessCanSaveSettings","readyToSave","sdCanStart","tracking","cameraControl",
                "focusMode","focusModeAvailable","focusModeReady","focusModePending","requestedFocusMode",
                "wirelessZoomRange","wirelessLensReady","importedLUTs","autoLogActive","autoImport","autoLogLUT","wirelessAutoRestore")
            info["mode"] = usb ? "USB Webcam" : standalone ? "Wireless Video" : wifi ? "Wi-Fi control" : "Disconnected"
            info["tools"] = Tool.catalog.map { ["name":$0.name,"effect":$0.description,"readOnly":readers.contains($0.name)] as Object }
            info["uiOnly"] = ["Enable Local MCP, Share preview frames and USB automatic movement", "Release gimbal protection", "Pair approval", "Choose SD resolution on camera", "Import, rename and delete LUT files", "Delete scenes", "Choose Mac recording folder and format", "Virtual camera provisioning"]
            info["limits"] = ["No live Wi-Fi audio playback", "Wireless audio is an indicator, not dBFS", "Import copies latest MP4 only", "No wireless keyframe sequences", "Focus acknowledgement does not verify sharpness"]
            return info
        case "get_camera_settings":
            var settings = fields("cameraExposureMode","cameraEVThirds","cameraISOChoices","iso","shutterSeconds",
              "cameraShutterDenominators","cameraManualKelvin","whiteBalanceMode","cameraMicMuted","cameraMicGainDB",
              "cameraMicGainRangeDB","cameraChannels","cameraColorProfile","cameraFPS","cameraVideoFormat",
              "focusMode","focusModeAvailable","focusModeReady","focusModePending","requestedFocusMode",
              "cameraSettingStatus","cameraSettingPending","wirelessZoom","wirelessZoomRange","wirelessLensReady","wirelessAudio")
            settings["whiteBalanceKelvin"] = ["minimum":2000,"maximum":10000,"step":100]
            settings["evThirdsAutoOnly"] = [-9,9]
            settings["colorChoices"] = ["Normal","D-Log M","HLG (experimental)"]
            settings["missingValues"] = "Unreported or unavailable. Autofocus comes from Pocket lens reports. Use camera_setting refresh for exposure and white balance."
            return settings
        case "get_workflows":
            return [
              "connect":"USB Webcam is detected automatically. For Video, join the Pocket network and use dji_connection connect. For assisted joining scan and choose the matching name with join. This switches Wi-Fi.",
              "autoFrame":"With a centered subject and autoFrameReady, call auto_frame start. Verify autoFrameBusy clears, autoFrameStatus and tracking idle. Use get_frame with consent to check the result.",
              "virtualCamera":"Select the destination in Record and enable remote start locally. Use virtual_camera start then select virtualCamera in the receiving app. Stop when done.",
              "calibration":"Use Adjust → Lens for three manual points or a black and white chart. With a savedRadial for this setup, use calibrate_lens saved. Set look radial to zero to disable.",
              "preview":"With Share preview frames enabled, wait for frameReady and call get_frame before and after a change. Check movement has settled and frameID has advanced. The JPEG includes preview rotation and mirror. Tracking and focus coordinates use the unrotated, unmirrored camera image.",
              "framing":"Check clearance and tracking idle. Use aim on USB or wireless_aim in Video with wirelessAimReady. Check measured or wirelessPanDegrees and wirelessTiltDegrees. Save only when ready. Recall using IDs returned by status.",
              "preset":"save_wireless_scene takes name and includeSettings. recall_wireless_scene takes id. Wait for wirelessSceneBusy false and inspect wirelessSceneStatus. A partial recall can leave settings changed. Stop with stop_wireless_scene.",
              "restore":"Turn on wireless_restore only with a clear gimbal and settled framing. Reconnect in Aim with the same format. Confirm wirelessSceneStatus. Restoration can move the camera automatically.",
              "monitor":"Choose monitor_dlog_m profile from importedLUTs. Check autoLogActive in standalone D-Log M. Use look for creative grading. Neither changes SD footage.",
              "tracking":"Use dji_tracking select with normalized unrotated top-left x,y,width,height, minimum 0.09 per side. Inspect tracking and cameraTarget. Confirm the box visually. Stop and wait for idle. Unlock Aim in the app.",
              "exposure":"camera_setting accepts one change per call. Check cameraSettingPending then cameraSettingStatus and the readback. Manual before ISO or shutterDenominator. Auto before evThirds.",
              "focus":"Read get_camera_settings.focusMode over Wi-Fi. When focusModeReady, send wireless_lens with focusMode AF-S or AF-C alone. Wait for focusModePending false and verify cameraSettingStatus and reported focusMode. In standalone Video, use a separate x,y call for a focus point. Check sharpness separately.",
              "audio":"camera_setting micMuted and micGainDB affect the Pocket. microphone affects the Mac mix only. No headphones feed over Wi-Fi.",
              "SD":"Check sdCanStart, storage, camera microphone and profile. If sdFirstMuteSecond appears during a take, review sound there even after unmuting. sd_record start. Verify sdState Recording and advancing sdSeconds. Stop then wait for Idle and sdWriting false. If autoImport is false, use import_latest. Inspect importStatus. Check split files separately.",
              "Mac":"USB live required. Check audioSignal, input and codec. record start, verify recording, then record stop and wait for finalizing false. Check lastTake. Look bake affects Mac files only."
            ]
        default:
            var issues = [String]()
            if !usb && !wifi { issues.append("Choose Webcam over USB or connect Wi-Fi in Video mode.") }
            if standalone && !yes("wirelessPreview") { issues.append("Waiting for preview. Check Wi-Fi and camera mode.") }
            if yes("cameraMicMuted") { issues.append("Pocket microphone muted.") }
            if usb && (yes("macMuted") || s["audioSignal"] as? Bool == false) { issues.append("Check Mac mix and source signal.") }
            if yes("cameraControl") { issues.append("Gimbal protected. Stop tracking and re-enable Aim locally to move.") }
            var info = fields("focusMode","focusModeAvailable","focusModeReady","focusModePending","requestedFocusMode",
              "autoFrameStatus","autoFrameBusy","virtualSharing","virtualPending","virtualCamera",
              "frameSharing","frameReady","sdFirstMuteSecond","error","wifiStatus","wirelessStatus","sdStatus","tracking","cameraSettingStatus","importStatus","wirelessSceneStatus","audioRouteNote","sdState","sdWriting","recording","drops","cameraRemainingSeconds")
            info["checks"] = issues
            return info
        }
    }
}
