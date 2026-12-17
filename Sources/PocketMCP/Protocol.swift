import Foundation

public typealias Object = [String: Any]
public struct CommandError: LocalizedError {
    public let errorDescription: String?
    public init(_ detail: String) { errorDescription = detail }
}

public struct Tool {
    let name: String
    let description: String
    let properties: [String: Object]
    let required: [String]

    init(_ name: String, _ description: String, _ properties: [String: Object] = [:], required: [String]? = nil) {
        self.name = name; self.description = description; self.properties = properties
        self.required = required ?? properties.keys.sorted()
    }
    var schema: Object {
        ["name": name, "description": description,
         "inputSchema": ["type": "object", "properties": properties, "required": required, "additionalProperties": false] as Object,
         "annotations": ["readOnlyHint": Discovery.readers.contains(name), "destructiveHint": false, "openWorldHint": false]]
    }
    private static let number = ["type": "number"]
    private static let integer = ["type": "integer"]
    private static let flag = ["type": "boolean"]
    private static let string = ["type": "string"]
    private static func choices(_ values: String...) -> Object { ["type":"string", "enum":values] }
    public static let catalog: [Tool] = [
        Tool("get_capabilities", "Start here. Current camera mode, availability flags, complete tool catalog, UI-only actions and limitations."),
        Tool("get_frame", "Return one current USB or Wi-Fi preview as a JPEG image plus frame metadata. Includes preview rotation, mirroring and colour, without UI overlays. Requires Share preview frames in Local MCP. Use after motion settles to check framing or lighting."),
        Tool("get_camera_settings", "Read camera exposure, lens, audio, colour and allowed values. Missing values are unknown."),
        Tool("auto_frame", "With Wi-Fi, manual control, a clear gimbal and a centered subject, start briefly uses DJI tracking, stops it, then moves and zooms once. Check autoFrameReady first and autoFrameBusy, autoFrameStatus, tracking and actual framing afterward. Cancel cannot undo movement.", ["action":choices("start","cancel")]),
        Tool("virtual_camera", "Share the processed preview with local video apps using the selected virtual camera, without audio. Start requires explicit session opt-in. Check virtualPending, virtualSharing and error.", ["action":choices("start","stop")]),
        Tool("calibrate_lens", "Between takes, chart measures a single horizontal black/white boundary across the live original, away from center, and replaces the saved radial correction for this camera, format and zoom. Use only with a prepared chart. Apply saved with saved. Changes the Mac look, never the SD original.", ["action":choices("chart","saved")]),
        Tool("get_workflows", "Read instructions for connecting, framing, tracking, recording and importing."),
        Tool("get_diagnostics", "Check connection, movement locks, audio warnings, storage, import and application errors."),
        Tool("save_wireless_scene", "Save a named standalone position with thumbnail. includeSettings adds available camera settings. Check wirelessCanSaveSettings first.", ["name":string,"includeSettings":flag], required:["name"]),
        Tool("recall_wireless_scene", "Move the physical head and restore saved settings from wirelessScenes. Check clearance, then wirelessSceneBusy and wirelessSceneStatus.", ["id":string]),
        Tool("stop_wireless_scene", "Cancel remaining steps of a wireless recall. Sent commands can finish."),
        Tool("wireless_lens", "Choose one action with idle tracking. For autofocus over Wi-Fi check focusModeReady, send focusMode AF-S (single) or AF-C (continuous), then verify focusMode and cameraSettingStatus in get_camera_settings when focusModePending clears. Standalone Video also accepts zoom from wirelessZoomRange OR normalized unrotated top-left x,y for a focus point. Neither mode nor point proves sharpness.", ["zoom":number,"x":number,"y":number,"focusMode":choices("AF-S","AF-C")], required:[]),
        Tool("wireless_restore", "Set automatic framing recall for this Pocket. Enabling saves the current settled framing and may physically move the gimbal on future connections. Check clearance and wirelessAutoRestore.", ["enabled":flag]),
        Tool("monitor_dlog_m", "Choose a conversion from status.importedLUTs for the wireless preview. Supply profile OR disable:true. Only active with camera D-Log M. Never changes the SD original.", ["profile":string,"disable":flag], required:[]),
        Tool("auto_import", "Enable or disable copying the latest MP4 after future OpenPocket SD takes. Split takes require manual verification.", ["enabled":flag]),
        Tool("status", "Read live connection, recording and audio state, measured PTZ, limits, saved position IDs, look, and pending targets. No images or sound."),
        Tool("aim", "USB only. Move the physical gimbal or zoom. Supply absolute raw values from status. Pan and tilt use arcseconds. Check clearance first. Poll status for feedback.",
             ["pan":integer,"tilt":integer,"zoom":integer], required: []),
        Tool("stop_motion", "Cancel further OpenPocket joystick, transition and keyframe commands."),
        Tool("save_position", "Save the settled camera position with a local thumbnail.", ["name":string]),
        Tool("recall_position", "Move to a saved position by ID. Uses the UI transition duration. Check clearance first.", ["id":string]),
        Tool("transition", "Set seconds for preset recalls. Zero selects immediate recall.", ["seconds":number]),
        Tool("keyframes", "Move through saved position IDs in order, starting at the current pose. Check clearance first.",
             ["ids":["type":"array","items":string,"minItems":1],"secondsPerLeg":number]),
        Tool("dji_connection", "Scan Bluetooth, then pass the exact nearby camera name to bluetooth or join. Join may switch Mac Wi-Fi. Connect uses an already joined network. Remember enables automatic joining with this USB camera. Disconnect ends control only.",
             ["action":choices("scan","bluetooth","stopBluetooth","join","connect","disconnect","remember","forget"),"camera":string], required:["action"]),
        Tool("camera_setting", "Change ONE physical Pocket setting via Wi-Fi. Set exposure mode before ISO or shutter (denominator in seconds, e.g. 60 for 1/60 s). colorProfile changes native Video colour while idle. EV in thirds (−9…9) requires Auto. Choose 2000–10000 K in 100 K steps. Pocket mic gain (−12…12 dB) and mute affect incoming sound. Check cameraSettingPending, cameraSettingStatus and reported values.",
             ["kelvin":integer,"evThirds":integer,"iso":integer,"shutterDenominator":integer,
              "colorProfile":choices("Normal","D-Log M","HLG"),"exposureMode":choices("Auto","Manual"),"channels":choices("Mono","Stereo"),
              "micMuted":flag,"micGainDB":integer,"action":choices("refresh","autoWhiteBalance")], required: []),
        Tool("wireless_aim", "Move the physical Pocket in standalone Video. Choose Aim in the UI first. Absolute wireless pan −48…58° and/or tilt −44…70° in 0.1° units relative to native pitch wrap. Check wirelessPanDegrees and wirelessTiltDegrees for feedback.", ["panDegrees":number,"tiltDegrees":number], required:[]),
        Tool("dji_tracking", "Center or select can move the camera. Select takes a normalized top-left x, y, width and height in unrotated camera space, at least 0.09 per side. Verify status.",
             ["action":choices("connect","center","select","check","stop"),"x":number,"y":number,"width":number,"height":number], required:["action"]),
        Tool("protect_gimbal", "Block OpenPocket movement and automatic recall. Select the subject on the Pocket touchscreen. Does not start or confirm camera tracking."),
        Tool("microphone", "Choose a Mac input by name from status between takes. Mute or attenuate the Mac recording mix, never the camera. Level is linear, 0 to 1. Enable monitor only with headphones.",
             ["input":string,"muted":flag,"level":number,"automatic":flag,"monitor":flag], required: []),
        Tool("import_latest", "Copy the newest SD entry if it is a Pocket MP4 to Movies/OpenPocket/Imports. Never overwrites or deletes. Check importing, importStatus and importedClip."),
        Tool("sd_record", "Start or stop recording on the Pocket microSD in standalone Video mode over Wi-Fi. Poll sdState and sdPending. Disconnecting does not stop recording.", ["action":choices("start","stop")], required:["action"]),
        Tool("record", "Control a local movie. Start respects countdown, selected microphone and silence checks. Poll status for completion.",
             ["action":choices("start","stop","pause","resume","cancel_countdown")]),
        Tool("codec", "Choose local QuickTime codec while idle.", ["value":choices("HEVC","H.264","ProRes 422")]),
        Tool("preview", "Set monitor orientation, focus peaking or clipping overlay. Rotation is clockwise degrees.",
             ["histogram":flag,"rotation":["type":"integer","enum":[0,90,180,270]], "mirror":flag, "clipping":flag, "peaking":flag], required: []),
        Tool("look", "Set software adjustments, a profile from status.profiles and strength from 0 to 1. Compare original affects preview only. Bake changes require idle capture.",
             ["profile":string,"strength":number,"compareOriginal":flag,"exposure":number,"temperature":number,"saturation":number,"contrast":number,"vibrance":number,"shadows":number,"highlights":number,"radial":number,"reset":flag,"bake":flag], required: [])
    ]

    // Check calls again in the GUI. A local sender need not use our stdio helper.
    public static func validate(_ name: String, _ args: Object) throws {
        guard let tool = catalog.first(where: { $0.name == name }) else { throw CommandError("Unknown tool. Request tools/list.") }
        guard !args.isEmpty || tool.properties.isEmpty else { throw CommandError("Provide a setting for \(name).") }
        if name == "monitor_dlog_m", args.count != 1 || (args["profile"] == nil && args["disable"] as? Bool != true) {
            throw CommandError("Supply a profile from importedLUTs or disable:true.")
        }
        if name == "wireless_lens", Set(args.keys) != ["zoom"], Set(args.keys) != ["x","y"], Set(args.keys) != ["focusMode"] {
            throw CommandError("Supply exactly one lens action (zoom, focusMode, or both x and y).")
        }
        if name == "camera_setting", args.count != 1 {
            throw CommandError("Received \(args.count) settings. Send exactly one and verify the result before the next.")
        }
        if name == "dji_tracking" {
            let selecting = args["action"] as? String == "select"
            guard selecting ? Set(args.keys) == ["action","x","y","width","height"] : args.count == 1 else {
                throw CommandError("Supply all four rectangle coordinates with select only.")
            }
        }
        if name == "dji_connection", args["camera"] != nil, !["join","bluetooth"].contains(args["action"] as? String ?? "") {
            throw CommandError("Supply a camera name only with join or bluetooth.")
        }
        for key in tool.required where args[key] == nil { throw CommandError("Missing \(key) for \(name).") }
        for (key,value) in args {
            guard let spec = tool.properties[key] else { throw CommandError("Unknown parameter \(key) for \(name).") }
            let valid: Bool
            switch spec["type"] as? String {
            case "boolean": valid = CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID()
            case "number", "integer":
                valid = CFGetTypeID(value as CFTypeRef) == CFNumberGetTypeID() &&
                    (value as? NSNumber)?.doubleValue.isFinite == true && (spec["type"] as? String != "integer" || value is Int)
            case "string": valid = value is String
            case "array": valid = (value as? [String])?.isEmpty == false
            default: valid = false
            }
            guard valid else { throw CommandError("Invalid \(key). Check tools/list for the required type.") }
            if let values = spec["enum"] as? NSArray, !values.contains(value) {
                throw CommandError("Invalid \(key) \(value). Choose one of \(values).")
            }
        }
    }
}

public struct ProtocolSession {
    public init() {}
    private var initialized = false
    public mutating func receive(_ data: Data, call: (String,Object) throws -> Object) -> Object? {
        var id: Any = NSNull()
        func failure(_ code: Int, _ message: String) -> Object {
            ["jsonrpc":"2.0","id":id,"error":["code":code,"message":message] as Object]
        }
        let raw: Any
        do { raw = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) }
        catch { return failure(-32700, "Invalid JSON") }
        guard let request = raw as? Object, request["jsonrpc"] as? String == "2.0",
              let method = request["method"] as? String else { return failure(-32600,"Invalid request") }
        guard let requestID = request["id"] else { return nil } // Never act on notifications.
        guard requestID is String || (requestID is Int && CFGetTypeID(requestID as CFTypeRef) != CFBooleanGetTypeID())
        else { return failure(-32600, "Invalid request ID") }
        id = requestID
        let params = request["params"] as? Object ?? [:]
        let result: Object
        switch method {
        case "initialize":
            guard let version = params["protocolVersion"] as? String else { return failure(-32602, "Missing protocolVersion") }
            let versions = ["2025-11-25","2025-06-18","2025-03-26","2024-11-05"]
            result = ["protocolVersion": versions.contains(version) ? version : versions[0],
                      "instructions": Discovery.instructions, "capabilities":["tools":Object()], "serverInfo":["name":"openpocket","version":"1.0.0"]]
            initialized = true
        case "ping": result = [:]
        case _ where !initialized: return failure(-32002,"Initialize first")
        case "tools/list": result = ["tools":Tool.catalog.map(\.schema)]
        case "tools/call":
            guard let name = params["name"] as? String, let args = (params["arguments"] ?? Object()) as? Object else {
                return failure(-32602,"Supply a tool name and an arguments object")
            }
            do {
                try Tool.validate(name, args)
                var state = try call(name,args)
                var content: [Object] = []
                if name == "get_frame" {
                    guard let jpeg = state.removeValue(forKey: "jpeg") as? String, !jpeg.isEmpty else {
                        throw CommandError("No JPEG returned. Check the preview and update both OpenPocket and its helper.")
                    }
                    content.append(["type":"image", "mimeType":"image/jpeg", "data":jpeg])
                }
                let json = try JSONSerialization.data(withJSONObject: state, options: .sortedKeys)
                content.append(["type":"text","text":String(decoding: json, as: UTF8.self)])
                result = ["content":content,"isError":false]
            } catch {
                result = ["content":[["type":"text","text":error.localizedDescription]],"isError":true]
            }
        default: return failure(-32601, "Method not found")
        }
        return ["jsonrpc":"2.0","id":id,"result":result]
    }
}
