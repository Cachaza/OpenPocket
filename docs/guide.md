# Recording guide

[Install OpenPocket](../README.md#install) · [Watch the demo](https://cachaza.dev/blog/openpocket/#demo) · [Tested features](features.md)

Choose where you want the file to end up. Both modes let you aim the camera and save a shot. Leave room for the gimbal to turn.

| | Pocket microSD | Mac |
| --- | --- | --- |
| Camera mode | [Video over Wi-Fi](#record-on-the-pocket-over-wi-fi) | [Webcam over USB](#record-on-the-mac-over-usb) |
| Sound | Pocket or a transmitter paired to it | Choose the Pocket or a Mac input before recording |
| Picture | Monitor at 720p and record at the camera’s chosen resolution | Record the USB feed with optional colour adjustments |
| Find the file | Import to `~/Movies/OpenPocket/Imports` | Press ⌘O to open the recording folder |

Click the current workspace again to show or hide its inspector. **Record** has the recording options, **Adjust** changes the look and **Automate** manages saved shots.

## Record on the Pocket over Wi-Fi

1. Insert a microSD card, disconnect USB and select **Video** on the Pocket. Set the recording resolution and frame rate on the camera.
2. Click **Connect wirelessly**. Choose **Find nearby cameras → Join** next to your Pocket. If you're already on its network, click **Connect Wi-Fi control**. Joining can interrupt your usual Wi-Fi.
3. Drag the picture in **Aim**. To follow someone, choose **Track** and draw a box around them. Make sure the green box follows the right person.
4. Check the mic on the Pocket. Enable **Import latest clip after recording** if you want a copy on your Mac.
5. Click **Record to SD**. Check the timer advances. Click **Stop SD** and wait for **Idle**. If the connection drops, check the camera and stop it there.

**Before clearing the card**, play the copy with sound and check its duration. Wireless import copies the latest MP4 only. If the Pocket split a take, use a card reader to copy every part.

<details>
<summary>Camera settings, saved shots and preview quality</summary>

Click the exposure readout to set ISO, shutter, exposure, white balance or colour. Wait for confirmation. Normal and D-Log M have been tested. HLG is experimental.

Choose **Stop tracking** and return to Aim before [saving a scene](wireless-scenes.md). You can save the framing alone or include camera settings. Keyframe playback requires USB.

The preview may take time to resume after a quick reconnect. Its resolution appears separately from the SD format. [Monitor LUTs](studio.md), mirror and rotation leave the SD original untouched. The Pocket sends a mic level indicator over Wi-Fi. To listen, play back a test recording. If the Pocket reports mute during a take, Record retains the first timestamp until the next take or disconnect.

[Framing limits](wireless-framing.md) · [Hardware results](standalone.md) · [Local MCP commands](automation.md#standalone-video)

</details>

## Record on the Mac over USB

1. Connect the Pocket with a USB data cable. Select **Webcam** on the camera and allow camera access on the Mac.
2. Check the resolution in the toolbar. Click the mic on the preview and choose an input. For a directly paired Mic 2, select **Use Pocket audio** and unmute on the Pocket.
3. Drag the preview in **Manual** to frame your shot. Press ⌘R to start and again to stop. Press ⌘O to find the file and play it back with sound.

<details>
<summary>Aiming, zoom and focus check</summary>

In **Automate**, drag and hold the joystick to aim. Release it to stop requesting steps. Use arrows for one step. In Manual, grab a subject in the preview and drag it toward its new position. Release to stop sending targets. Drag scale is approximate. Sliders set absolute positions. **Home** asks before moving to the device default. Scroll over the preview or use ⌘= and ⌘− to zoom. Use ⌘0 in Automate to reset zoom. Click the preview to inspect sharpness and click again or press Escape to return. This only magnifies the monitor. The readout shows raw camera units. If directional controls run backwards, use **Direction**. Rotate and mirror affect the preview independently.

</details>

<details>
<summary>Save and recall a shot</summary>

Let the head settle, then click **+** in **Scenes** or press ⌘S. Name the shot. Click its number to recall it. Click **Scenes** for the full thumbnail strip. Set **Recall (sec)** to zero for a direct move or a positive duration for an eased physical transition. Right-click it to rename, delete or add a motion keyframe. Use ⌥1 through ⌥9 for the first nine scenes. The original ⌘ shortcuts also work. **Restore on connection** is opt-in and can move the camera immediately on launch or reconnect. Keep the same mount and orientation. Check the live image against the thumbnail, especially after power cycling.

</details>

<details>
<summary>Move between keyframes</summary>

For a move, add positions in order and enter seconds per leg. Playback starts at the current pose. ⌘. cancels further commands. The camera may finish its last step.

</details>

<details>
<summary>LUTs, exposure aids and colour adjustments</summary>

Open **LUTs** for built-in previews, strength and import. Choose a unit-domain Rec.709 3D `.cube`, opaque 8-bit PNG atlas or the separate **Hald PNG** option. OpenPocket remembers your selected profile and keeps imported copies under `~/Library/Application Support/OpenPocket/LUTs`. Use the menu beside a copy to rename or remove it. Under **Adjust → Mac adjustments**, tune the preview’s temperature, exposure, highlights, shadows, vibrance, contrast, saturation and radial distortion. **Histogram** shows dark pixels on the left and bright pixels on the right. Height shows relative pixel counts for each color. Peaks pressed against an edge can mean lost detail. **Clipping warnings** mark saturated highlights red and black pixels blue. **Focus peaking** marks contrast edges green. These aids stay off the recording. **Compare original** bypasses grading on the monitor. These are software operations. **Apply look to recording** is off by default. Choose it before recording. Preview rotation and mirroring never change the file.

</details>

<details>
<summary>Record, pause and find a take</summary>

Press the red record button (⌘R). An optional **Record → Capture → Start delay** gives you time to get into position. During the countdown, press ⌘R again or click the countdown to cancel. While recording, press ⌘P to pause or resume and ⌘R to stop. Use the menu-bar camera icon for controls in other apps. Right-click the last-take button to record another file or move the last one to Trash after confirmation. Use the last-take button to reveal the file or ⌘O to open the recordings folder. Files default to `~/Movies/OpenPocket`. Review the drop count, longest frame gap and audio before dismantling your setup. Prefer stopping before disconnecting USB.

</details>

## Add Wi-Fi control to USB

### Change settings on the camera

<details>
<summary>Connect Wi-Fi and change autofocus, exposure or white balance</summary>

Keep USB in Webcam mode for video. Open the gimbal menu, choose **Find nearby cameras**, select your Pocket and choose **Join** beside its name. Approve on the Pocket if requested. Allow Bluetooth and Local Network access. macOS can also require Location access to identify Wi-Fi networks. OpenPocket never requests coordinates. Alternatively, join the Pocket network in macOS and choose **Connect Wi-Fi control**.

Check the connected camera name before enabling **Auto-join with USB**. This switches the Mac’s Wi-Fi to that Pocket on launch or USB reconnection. Use Ethernet if you need continuous internet. Turn the option off to stop future automatic joins. Disconnecting control leaves macOS on the current network.

Open the camera settings in the top right of **Record**. When the Pocket reports its autofocus mode, choose **AF-S** to focus once or **AF-C** for continuous adjustment. Stop ActiveTrack before switching. Check the image for sharpness after the Pocket confirms the mode.

Open **Adjust → On the Pocket**.

- Check the reported ISO and shutter speed. In Auto exposure, use **Compensation** to adjust the camera in thirds of a stop. Choose **Manual** to set **ISO** and **shutter speed**. The shutter menu excludes exposures longer than the current frame interval.
- Move the manual white balance slider and click **Apply** to send the chosen temperature. **Auto** returns control to the Pocket. “Saved manual” is the last manual setting, even while Auto is active.
- Wait for camera confirmation. Click **Refresh** after changing settings on the touchscreen or if readings are missing. Check the Pocket before relying on an unconfirmed change. Disconnect Wi-Fi control in the gimbal menu and rejoin your usual network when done.

Camera changes affect incoming video, including clean recordings. Reset in **Mac adjustments** only resets software effects. [Tested settings and limits](pocket3-controls.md#camera-settings-over-wi-fi-while-usb-is-live).

</details>

### Track a subject from the Mac

<details>
<summary>Start and stop ActiveTrack in Webcam mode</summary>

1. Keep the Pocket 3 in Webcam mode over USB and leave the gimbal clear. Connect as described [above](#change-settings-on-the-camera).
2. Check the camera name and select **Pocket** in the gimbal menu. ⌘T toggles between Pocket and Manual. In Manual, dragging moves the camera.
3. Drag from one corner of the subject to the opposite corner in the live image. The white rectangle is your selection. Release to send it to the Pocket. A green box follows the coordinates the camera reports. **Track center** can pick the background if your subject is off center.
4. Choose **Stop tracking** and check for idle before disconnecting or switching back to Manual. Disconnecting alone can leave the camera following. Rejoin your usual Wi-Fi when finished.

**Without Wi-Fi**, choose Pocket and double-tap the subject on the camera. For a live box, first use **Pocket → Find nearby cameras** to connect Bluetooth. Tap outside the target on the camera to stop. [Setup limits and hardware results](camera-tracking.md).

</details>

## Audio

<details>
<summary>DJI Mic 2</summary>

Leave the transmitter paired to the Pocket. Unmute the microphone on the Pocket itself, choose **Record → Capture → Use Pocket audio** and speak while watching both meters. The camera sent 48 kHz stereo audio after unmuting. The live meter estimates the source from channel differences. “Likely DJI Mic 2” is an inference. USB alone gives no verified transmitter identity or mute flag. With Wi-Fi control connected, OpenPocket can read and change the Pocket’s mute and gain for the tested single-transmitter setup. Make a short playback check before a real take. [On/off/reconnect measurements](mic-and-wireless.md).

</details>

<details>
<summary>Pocket mic controls</summary>

Open **Microphone settings → Pocket audio · Wi-Fi** for Mono/Stereo, **Mute Pocket mic** and **Pocket gain** (−12 to +12 dB). Mute and gain appear with a compatible transmitter report. They change the camera audio upstream of Mac apps. For a directly paired Mic 2, leave the input on **Use Pocket audio**.

</details>

<details>
<summary>Mac mic controls</summary>

**Mute Mac recording** and level change Mac recordings and headphone monitoring. Meters show the original input. With audio selected, **Auto-switch DJI receivers** prefers a single recognized Mac receiver, restores the previous input on disconnect and uses Pocket audio when a preferred device goes missing. This is on by default. Turn it off to require explicit selection. Input changes wait until the take finishes. Video only stays off. A directly paired transmitter uses the Pocket audio route throughout.

</details>

## Frame once, calibrate or share

**Auto frame** uses the Pocket's own target. Between takes, connect Wi-Fi, clear the gimbal and put the subject near the center. Choose Manual (USB) or Aim (Video) and click **Auto frame** in the top bar. You can also draw a tracking box first and use Auto frame on the active target. It stops ActiveTrack, switches to manual control and adjusts the physical pose and zoom once. Check the result. A center selection can latch onto the background. Escape cancels pending steps. If the connection drops, check the Pocket screen for active tracking.

**Adjust → Lens → Calibrate** freezes the original view in memory. Mark one end, the middle and the other end of the same straight edge near the side of the picture. A door frame or a long shelf works well. For **Auto**, fill the frame with a black and white chart with one horizontal boundary above or below center. Keep the middle half free of other edges. Compare with **Original**, then save. **Use saved** loads the coefficient for that camera, source, format and zoom. At a different zoom reset the radial slider and recalibrate. Correction affects the preview, virtual output and Mac recordings with the look applied. The SD original stays clean.

**Record → Virtual camera** is in the inspector. Click Record again if the inspector is hidden. On a local build, enable [OBS Virtual Camera](https://obsproject.com/kb/virtual-camera-troubleshooting) in macOS and leave OBS's own virtual output stopped. Choose **OBS Virtual Camera** in OpenPocket and click **Share preview**, then select that camera in the receiving app. Keep OpenPocket running. Choose audio separately. Stop sharing in the top bar or menu bar. A wireless preview is upscaled from 720p. [Other builds and testing](../CameraExtension/README.md).

## More controls

<details>
<summary>Viewfinder</summary>

Open **Histogram** or **Adjust** directly over the monitor. The joystick sits above the framing controls when there is room and the Automate inspector is closed. ⌥⌘I hides or reveals detailed controls. ⇧⌘F clears monitor overlays.

</details>

<details>
<summary>Monitor</summary>

Use the grid menu for thirds, a center mark or a vertical 9∶16 crop guide. These overlays stay out of recordings and thumbnails. Pin the window to keep it visible above other apps. ⇧⌘F toggles focus mode. ⌥⌘I toggles the inspector. The inspector moves below the preview when that makes better use of the available space.

</details>

<details>
<summary>Stills</summary>

Press ⇧⌘S or click the camera button to save a full preview JPEG in the recordings folder. The still includes preview orientation and the currently displayed look. Guides and the focus-check crop stay out of it.

</details>

<details>
<summary>Codec and storage</summary>

Start with HEVC for smaller files. Choose H.264 for compatibility or ProRes 422 for editing on fast storage. The short [UHD ProRes test](evidence/production-controls.txt) used about 71 MB/s. ProRes cannot recover detail lost in the webcam stream. Remaining recording time appears once the movie grows on disk. It estimates Mac disk capacity at the observed rate, which can change during a take.

</details>

<details>
<summary>Hands-free recording</summary>

Enable **Record → Capture → Hand gestures** for a test. Hold index and middle fingers up for one second to start. Lower your hand, then hold an open hand to stop. Experimental detection can miss cues or trigger unexpectedly. Verify the record indicator and keep ⌘R available.

</details>

<details>
<summary>Mounted card import</summary>

Mounted card import copies MP4, MOV, M4V and LRF files to `~/Movies/OpenPocket/Imports`. Choose a DCIM folder or mounted card. Automatic import remembers a removable local volume's UUID and runs on mount or app launch. It skips identical files, reports conflicting names and leaves originals untouched. For a separate transmitter backup, mount its storage and choose **Record → Capture → Cards & Bluetooth → Import Mic 2 WAV files…**. This is a manual copy without automatic sync. For a wireless copy of the newest MP4, use the separate standalone Video importer.

</details>

<details>
<summary>Local automation</summary>

Enable **MCP activity → Local MCP** to let trusted clients running as your Mac user control the visible app, including physical moves and local recording. See the [tool reference and setup](automation.md). The helper ships inside the app and needs no network service.

</details>

<details>
<summary>Privacy</summary>

Presets, including JPEG thumbnails, are stored in `~/Library/Application Support/OpenPocket/Shots` as atomic JSON files keyed by a digest of the USB serial. Wireless scenes are saved separately in `~/Library/Application Support/OpenPocket/WirelessScenes` using a digest of the camera Wi-Fi name. Delete a position to remove its thumbnail. Preferences use the local defaults domain `org.openpocket.mac`. Bluetooth runs on request or for enabled auto-join. It supports pairing, network setup and status. OpenPocket stores a random local pairing ID and, for auto-join, the camera name and USB identifier. Optional Wi-Fi control communicates directly with the Pocket for status, tracking, camera settings, preview, recording and clip downloads. OpenPocket does not store Wi-Fi passwords. Missing telemetry can indicate that camera-side pairing is required. No data leaves the Mac through an internet service.

</details>

## Development

<details>
<summary>Build and run the hardware probes</summary>

```sh
swift test
./Scripts/diagnostics.sh
.build/diagnostics/formats
.build/diagnostics/uvc
.build/diagnostics/uvc --extensions
.build/diagnostics/audio
```

The default tests skip physical hardware. The USB and format probes above only read controls and enumerate formats. The audio probe needs microphone permission. It reads two seconds from the Pocket alone, prints per-channel peaks, saves no samples and exits with an error on digital silence. To exercise the app's camera code with an actual Pocket 3, quit other camera clients and run the opt-in commands in the [checklist](checklist.md). Those tests discard their recordings. The standalone capture tool instead leaves its explicitly named output file.

The package exposes a reusable `PocketKit` library. See [architecture](architecture.md), [measurements and specifications](interoperability.md), [static analysis](pocket-analysis.md), [control design](control-design.md) and [test logs](evidence). Development and distribution use the [MIT license](../LICENSE). Only Apple system frameworks and original code are linked. The public projects cited in the research are references, not bundled dependencies. FFmpeg is optional for independent file verification.

</details>

<details>
<summary>Signing and camera extension</summary>

The script compiles for the host architecture with SwiftPM, draws the original icon, assembles the app and verifies its signature. An optional `SIGN_IDENTITY` environment variable selects a local signing identity. No downloaded packages or paid developer membership are needed for the normal build. The optional [camera extension](../CameraExtension/README.md) is a separate, provisioned build. An ad-hoc rebuild can require granting camera or microphone access again.

</details>
