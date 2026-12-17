# Connect an AI client to OpenPocket

1. Open OpenPocket. Click the terminal icon in the top bar and enable **Local MCP**.
2. Click **Copy AI prompt** and paste it into your agent. For manual setup, use **Copy config** instead.
3. Reconnect the client. Try asking it to “Check my camera, microphone and storage without changing anything.” Click the terminal icon again to see recent actions.

**Only enable MCP for trusted software.** Local clients running as your Mac user can move the camera, change Wi-Fi and start recording. There is no separate approval for each client. The switch starts off and remembers your choice. Keep the app open while using it.

<details>
<summary>Manual setup and example configuration</summary>

If you move the app, copy the configuration again. The helper path depends on where OpenPocket is installed.

Register the executable inside the app as a stdio server. Use the actual absolute path to the build. For an app copied to Applications, a client with JSON configuration can use this entry.

```json
{
  "mcpServers": {
    "openpocket": {
      "command": "/Applications/OpenPocket.app/Contents/MacOS/OpenPocketMCP"
    }
  }
}
```

Restart or reconnect the client if it caches the tool list. The helper can advertise tools while the app is closed. Calls require the running app with Local MCP enabled. Start with `status` and check `live`, `input`, `audioSignal`, `measured`, `limits` and `recording`. A successful request means the app accepted it. Wait for observed position or recording state before relying on the result. Check status before repeating a timed-out action.

</details>

## Check framing or lighting

In the terminal menu, turn on **Share preview frames**. This separate switch is off by default. Any client with access to Local MCP can then request a current image. Check where your AI client sends images before enabling it.

1. Check `frameSharing` and `frameReady` in `get_capabilities`. Wait for a live preview over USB or Wi-Fi.
2. Call `get_frame` with `{}`. The first MCP content block is an `image/jpeg` image. The second is JSON text with `frameID`, `source` (`usb` or `wifi`), `width`, `height`, `rotation` (clockwise degrees) and `mirror`. The app logs the request in Activity without saving the JPEG.
3. After a requested move, wait for the physical position to settle. After a lighting or exposure change, let the camera adjust. Request another frame and check that its ID advanced within this session. Keep the same preview look for both images.

The JPEG shows the full monitor image with its current orientation, colour and LUT, without controls, guides, focus magnification or overlays. Its long edge is at most 1280 pixels, matching the wireless preview. Focus and tracking coordinates still refer to the unrotated, unmirrored camera image. For a stalled stream, the tool rejects frames older than the gimbal feedback window (300 ms) and returns an error. Reconnect if the preview does not resume.

## Framing, correction and virtual output

| Tool | Workflow |
| --- | --- |
| `auto_frame` | With a clear gimbal and centered subject check `autoFrameReady` and send `{"action":"start"}`. Uses DJI target feedback, stops tracking and moves once. Check `autoFrameBusy`, `autoFrameStatus`, measured position and tracking idle. Use `cancel` to interrupt. If protected, choose Manual or Aim in the app first. |
| `calibrate_lens` | With the [chart](guide.md#frame-once-calibrate-or-share) already in view, `{"action":"chart"}` measures and saves a correction. This replaces any saved coefficient for the current setup. Use `{"action":"saved"}` to recall it. Check `savedRadial` and `radial`. For manual point marking use Adjust. |
| `virtual_camera` | Select the destination locally and enable **Allow virtual camera start this session** under Local MCP. Use `{"action":"start"}` or `{"action":"stop"}`. Check `virtualCamera`, `virtualPending`, `virtualSharing` and `error`. Starting the sender cannot confirm an external client is receiving. No audio is sent. |

## Tool reference

Begin with the read-only tools. `get_capabilities` describes available operations, `get_workflows` explains sequences, `get_camera_settings` reads current values and `get_diagnostics` explains blockers. `status` returns the full state. Recheck after switching camera modes.

<details>
<summary>Status, connection and camera settings</summary>

| Tool | Arguments and effect |
| --- | --- |
| `get_frame` | No arguments. Returns one [live preview JPEG](#check-framing-or-lighting) with metadata when sharing is enabled. |
| `status` | No arguments. State includes reported PTZ, pending target, saved IDs, face and hand observations, errors, recording progress and available telemetry. Missing sensor fields are unknown. |
| `dji_connection` | `action` is `scan`, `bluetooth`, `stopBluetooth`, `join`, `connect`, `disconnect`, `remember` or `forget`. Use a unique `camera` from `nearbyPockets` for Bluetooth selection or joining. Join can also use the selected or remembered Pocket. |
| `camera_setting` | Requires Wi-Fi control with USB Webcam or standalone Video. Send one of `kelvin` (2000–10000 by 100), `evThirds` (−9…9 in Auto), `exposureMode` (Auto/Manual), `iso`, `shutterDenominator`, `colorProfile` (Normal/D-Log M/HLG, idle standalone Video), `micMuted`, `micGainDB` (−12…12), `channels` (Mono/Stereo) or `action` (autoWhiteBalance/refresh). |

</details>

<details>
<summary>Wireless lens, framing and scenes</summary>

| Tool | Arguments and effect |
| --- | --- |
| `wireless_lens` | One action per call. Wi-Fi control supports `focusMode` with USB Webcam or standalone Video. Standalone Video also accepts a supported `zoom` factor or normalized `x` and `y` in the unrotated camera image, origin top left. |
| `wireless_aim` | Standalone Video only. Choose Aim in the UI after tracking stops. Require `wirelessAimReady`. Send absolute `panDegrees` (−48…58), `tiltDegrees` (−44…70) or both. Values round to tenths. Omitted axes hold the last measured angle. Verify `wirelessPanDegrees` and `wirelessTiltDegrees` in subsequent status calls. See [coordinate limits](wireless-framing.md). |
| `save_wireless_scene` | Supply `name` and optional `includeSettings`. Check `wirelessCanSaveSettings` and read `wirelessScenes` after saving. |
| `recall_wireless_scene`, `stop_wireless_scene` | Recall by `id`. Check `wirelessSceneBusy` and `wirelessSceneStatus`. Stop cancels future steps only. |
| `wireless_restore` | Set `enabled` in Aim. This can move the gimbal on subsequent connections. Inspect `wirelessAutoRestore` and `wirelessSceneStatus`. |

**Switch autofocus**

1. Read `get_camera_settings`. Save `focusMode` if you plan to restore it. When `focusModeAvailable` is false the camera has not reported a recognized mode. Check Wi-Fi and reconnect if necessary.
2. With tracking idle and `focusModeReady` true, call `wireless_lens` with `{"focusMode":"AF-S"}` for single or `{"focusMode":"AF-C"}` for continuous. Skip the call if the mode already matches. The separate `wirelessLensReady` flag applies to zoom and point selection.
3. While `focusModePending` is true, `requestedFocusMode` is the target and `focusMode` is the latest camera report. Once pending clears, verify both `cameraSettingStatus` and `focusMode`. Check the image for sharpness separately.

If your client still lists only zoom and coordinates, reconnect the OpenPocket MCP server and refresh its tool list.

</details>

<details>
<summary>USB gimbal, saved positions and keyframes</summary>

| Tool | Arguments and effect |
| --- | --- |
| `aim` | USB only. Absolute integer `pan` and/or `tilt` in arcseconds, or `zoom` in device units. Read bounds from status. Supplying a single axis keeps the others. |
| `stop_motion` | No arguments. Cancels future movements. The motor can complete a command already sent. |
| `save_position` | `name` when `readyToSave` is true. Creates a local thumbnail and saved position. |
| `recall_position` | `id` from status. Moves the physical head. |
| `transition` | `seconds` for preset recalls. Zero requests an immediate move. |
| `keyframes` | Ordered nonempty `ids` and positive `secondsPerLeg`. Moves from the current pose. |

</details>

<details>
<summary>ActiveTrack and gimbal protection</summary>

| Tool | Arguments and effect |
| --- | --- |
| `dji_tracking` | Use `dji_connection` to connect with either USB preview or standalone Video. Legacy `action` = `connect` requires USB. Check `status` for `wifiControl`, `wifiStatus` and optional `wifiExposureAtConnection`. Actions `center` (may move the camera), `stop` and `check` are asynchronous. Verify `tracking` separately. A live `cameraTarget` provides normalized top-left x, y, width and height before monitor rotation and mirroring. Use `select` with `x`, `y`, `width` and `height` in the same coordinates. Keep the rectangle in frame with each side at least 0.09. Selection can move the camera. |
| `protect_gimbal` | Persist the local movement lock. Release in the UI after confirming ActiveTrack has stopped. `cameraControl` is this lock, `tracking` is a fresh DJI report or `unknown`, and `lastTrackingReport` is historical. The previous Mac tracking tool was removed. |

</details>

<details>
<summary>Recording, sound and file transfer</summary>

| Tool | Arguments and effect |
| --- | --- |
| `sd_record` | `action` is `start` or `stop`. Controls the physical microSD recorder in Video mode. Verify `sdState` and `sdPending`. |
| `import_latest` | No arguments. Copy the newest camera entry if it is a supported SD MP4. Check `importing`, `importPercent`, `importStatus` and `importedClip`. |
| `auto_import` | Set `enabled` before recording. Verify the resulting clip and check the card for earlier segments. |
| `record` | `action` is `start`, `pause`, `resume`, `stop` or `cancel_countdown`. Controls a local MOV only. Start respects delay and microphone checks. No silence override. Wait for finalization and inspect `lastTake` and `error`. |
| `codec` | Idle only. Set `value` to `HEVC`, `H.264` or `ProRes 422`. |
| `microphone` | Select `input` by unique display name from `inputs` or set `automatic` between takes. Change `muted` and linear `level` (0…1) during a take. These affect the Mac movie and headphones. Set `monitor` for headphone monitoring. Use `camera_setting` for hardware changes. |

</details>

<details>
<summary>Preview and colour</summary>

| Tool | Arguments and effect |
| --- | --- |
| `preview` | Any of `rotation` (0, 90, 180 or 270 clockwise), `mirror`, `clipping`, `peaking`, `histogram`. Monitor only. |
| `look` | Mac effects only. Choose `profile` from `profiles`, `strength` (0…1), `compareOriginal` (monitor only), `exposure`, `temperature`, `saturation`, `contrast`, `vibrance`, `shadows`, `highlights`, `radial` (−1/3…+1/3) or `bake`. Send `reset: true` alone to reset adjustments. Set bake before Mac recording. It is rejected during standalone Wi-Fi control. |
| `monitor_dlog_m` | Choose `profile` from `importedLUTs` or send `disable: true`. Check `autoLogLUT` and `autoLogActive`. This changes the wireless monitor only. |

</details>

## Examples

For an audio check, inspect `input`, `pocketMixEstimate`, `audioSignal`, `macMuted` and `macLevel`. The signal is measured before local processing. The estimate can change on the same input. A receiver change can require the camera session to restart. Wait for live input and fresh meter data before recording. If present, `lastBluetoothISO` and `lastBluetoothShutterSeconds` belong to the last received exposure topic, separate from USB frame metadata.

For a monitor-only test, call `preview` with `{"peaking":true}`. Check **Adjust → Focus peaking** in the window and call again with the original value. Mutating calls use the app's own controls and show the latest remote action. Status reads leave the inspector alone.

### Pocket control sequence

<details>
<summary>Connect and change a camera setting</summary>

1. Call `dji_connection` with `{"action":"scan"}`. Read `nearbyPockets` from `status`, then send `{"action":"join","camera":"<exact advertised name>"}`. This can switch the Mac’s Wi-Fi. Approve on the Pocket if requested. No password argument exists.
2. Check `wifiConnecting`, `wifiControl`, `wifiStatus` and `wifiCamera`. Verify that the name belongs to the USB camera. To reconnect after app launch or USB reconnection, send `{"action":"remember"}`. Use `forget` to turn it off. If already on the camera network, `connect` skips the Bluetooth join.
3. For each `camera_setting` request, wait until `cameraSettingPending` is false. Check `cameraSettingStatus` and read the actual setting in `status`. Telemetry can lag a command reply. Missing values are unknown. Do not retry writes blindly.
4. To change physical exposure, send `{"exposureMode":"Manual"}`, then separate `{"iso":100}` and `{"shutterDenominator":60}` requests. This means ISO 100 and 1/60 s. Choose from `cameraISOChoices` and `cameraShutterDenominators`. Check the live `iso` and `shutterSeconds`. To preserve a previous manual setup, restore it before `{"exposureMode":"Auto"}`.
5. For camera audio, use `{"micMuted":false}`, `{"micGainDB":0}` or `{"channels":"Stereo"}` separately. Verify `cameraMicMuted`, `cameraMicGainDB` and `cameraChannels`. Mute and gain require the supported transmitter report and a fresh matching audio configuration. These commands can change the audio arriving at every USB consumer. The separate `microphone` tool controls the Mac mix.
6. Stop tracking and confirm idle before disconnecting. Disconnecting control leaves macOS Wi-Fi associated. It does not undo camera changes.

</details>

### Standalone Video

<details>
<summary>Record to microSD and import the file</summary>

1. With USB unplugged, select Video on the Pocket. Use `dji_connection` with `{"action":"connect"}` if already on its network or use scan and join above. The USB-specific remember step does not apply.
2. Check `standaloneVideo`, `wirelessPreview` and increasing `wirelessFrames`. The monitor uses `wirelessWidth` and `wirelessHeight`. The SD format uses `cameraVideoFormat` and `cameraFPS`. The original `live` flag is for USB. `recording` refers only to the Mac writer.
3. While idle, use `camera_setting` with `{"colorProfile":"D-Log M"}` and verify `cameraColorProfile`. Manual exposure and shutter follow the sequence above. The `look` tool changes the monitor only. HLG is unverified.
4. Check `sdCanStart` and `cameraRemainingSeconds`. With recording authorized, send `sd_record` with `{"action":"start"}`. Wait for `sdPending` false, `sdState` Recording and increasing `sdSeconds`. Send `{"action":"stop"}` to the same tool. Wait for Idle and `sdWriting` false. Check `sdStatus` for problems. A missing state is unknown. A connection failure can leave the Pocket recording.
5. When `autoImport` is off, call `import_latest` after idle. Wait for `importing` false and a returned `importedClip`. Check `importStatus` for conflicts. Files are stored in `~/Movies/OpenPocket/Imports`. The import command never returns the clip itself.

</details>

## Trust boundary

The last reported `iso` and `shutterSeconds` prefer the camera Wi-Fi report, falling back to USB EXIF when available. `cameraEVThirds` is compensation in thirds of a stop. `cameraExposureMode` and `whiteBalanceMode` reflect queries. `cameraManualKelvin` is the stored manual temperature, including in Auto. Disconnect clears Wi-Fi readings.

Local clients with access as your macOS user can control recording on Mac or SD, import the latest clip, move the camera, change physical camera and mic settings and switch Mac Wi-Fi while enabled. There is no per-client approval prompt. Only enable this for trusted software. The helper uses standard input/output and a per-enable random CFMessagePort address in a private discovery file (directory mode 0700, file 0600). Turning Local MCP off invalidates the port. It does not undo actions or stop an active recording. The app opens no network listener. Status can include position names and device information. Only `get_frame` returns an image, and only when preview sharing is enabled. A separate MCP client may send state and images to its own provider.

<details>
<summary>Protocol and transport details</summary>

The [MCP lifecycle](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle), [stdio transport](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports) and [tool definitions](https://modelcontextprotocol.io/specification/2025-11-25/server/tools) are the public protocol references. The 60-second local reply deadline follows the [TypeScript SDK default](https://github.com/modelcontextprotocol/typescript-sdk/blob/v1.x/src/shared/protocol.ts). No SDK is bundled.

</details>

The Record workspace retains the first reported camera mute time during an SD take. The optional `sdFirstMuteSecond` field in `status` and `get_diagnostics` is measured in camera seconds. Check that part of the recording even after unmuting. A new take or disconnect clears the warning.
