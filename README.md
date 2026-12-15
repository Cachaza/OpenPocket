# OpenPocket

A local SwiftUI camera desk for the **DJI Osmo Pocket 3 in USB Webcam or standalone Video mode**. Frame a shot, save a named position with a thumbnail and record HEVC, H.264 or ProRes 422 video on a Mac. USB capture works offline. Wireless features use the camera’s own Wi-Fi network. No backend, account, analytics or subscription. This independent project is unaffiliated with DJI or Pocket+.

[Build from source](#install) · [Watch the walkthrough](https://github.com/Cachaza/OpenPocket/releases/download/v0.2.0/OpenPocket-demo.mp4) · [Feature status](docs/features.md) · [Privacy](PRIVACY.md)

![Record workspace with sample mountain landscape](docs/images/record.jpg)

**Source preview for the Pocket 3.** OpenPocket starts in **Record**. Use **Adjust** for colour, the RGB histogram, focus peaking and the LUT filmstrip. Use **Automate** for saved shots and local AI control. The inspector collapses to leave the viewfinder clear. Test your setup before an important take. [Hardware checklist](docs/checklist.md)

<details>
<summary>Adjust and Automate workspaces</summary>

![Adjust workspace with the monitor controls](docs/images/adjust.jpg)
![Automate workspace with scene controls](docs/images/automate.jpg)

</details>

The screenshots and walkthrough use sample telemetry and a public-domain [Glacier National Park photograph](https://commons.wikimedia.org/wiki/File:Stanton_and_Vaught_Reflection_4_12_16_%2826418334366%29.jpg) in place of live footage.

**DJI Mic 2.** Leave the transmitter paired to the Pocket. Unmute the microphone on the Pocket itself, choose **Capture → Use Pocket audio** and speak while watching both meters. The camera sent 48 kHz stereo audio after unmuting. The live meter estimates the source from channel differences. “Likely DJI Mic 2” is an inference. USB alone gives no verified transmitter identity or mute flag. With Wi-Fi control connected, OpenPocket can read and change the Pocket’s mute and gain for the tested single-transmitter setup. Make a short playback check before a real take. [On/off/reconnect measurements](docs/mic-and-wireless.md).

## Install

This preview is distributed as source. The build creates a locally ad-hoc signed app without Apple notarization. To build from source on a Metal-capable Mac with macOS 14 or newer, use full Xcode with its macOS SDK. The tested host used macOS 26.6, Swift 6.4.2 and SDK 27.2.

```sh
git clone https://github.com/Cachaza/OpenPocket.git
cd OpenPocket
./Scripts/build.sh
open dist/OpenPocket.app
```

The script compiles for the host architecture with SwiftPM, draws the original icon, assembles the app and verifies its signature. An optional `SIGN_IDENTITY` environment variable selects a local signing identity. No downloaded packages or paid developer membership are needed for the normal build. The optional [camera extension](CameraExtension/README.md) is a separate, provisioned build. An ad-hoc rebuild can require granting camera or microphone access again.

## Record on the Pocket over Wi-Fi

1. Insert a writable microSD card and select ordinary **Video** on the Pocket 3. Disconnect the USB data cable. Choose the recording resolution and frame rate on the Pocket. The tested combination is 4K30 in landscape.
2. In OpenPocket choose **Connect wirelessly**. If the Mac is already on the Pocket network, choose **Connect Wi-Fi control**. Otherwise use **Find nearby cameras**, select your Pocket and choose **Join**. Check the name. Joining can interrupt your usual Wi-Fi. Ethernet can stay connected.
3. Wait for the preview. A quick reconnect can take longer while the old video stream expires. The toolbar shows preview size and the lower bar shows the SD format. Click the exposure readout for Normal or D-Log M, exposure, ISO, shutter and white balance. Wait for each change to be confirmed. HLG is experimental.
4. Choose **Aim** to drag the picture or use arrow keys for one-degree steps. Choose **Track** and draw a box around your face to start camera-side ActiveTrack. Check the green box. Use **Stop tracking** before returning to Aim. [Wireless framing and limits](docs/wireless-framing.md). Zoom and focus are available in standalone Video. In **Automate**, [save a thumbnail and optional camera settings](docs/wireless-scenes.md). Keyframe playback still requires USB.
5. Check the microphone on the Pocket. Audio records to SD. There is no live Wi-Fi audio playback on the Mac. **Monitor** effects, including LUT, rotation and mirror, are local to the Mac. The camera records its own audio and colour profile. If the Pocket reports mute during a take, **Record** retains the first timestamp until the next take or disconnect. [Using a monitoring LUT and reading levels](docs/studio.md).
6. Click **Record to SD**. Check for **Recording** and an advancing counter. Click **Stop SD** and wait for **Idle**. If the link drops, check the Pocket itself and stop there if necessary. Quitting the app leaves the camera in control of the take.
7. Click **Import latest SD clip** or enable **Import latest clip after recording** before the take. This copies the newest entry if it is a supported MP4 to `~/Movies/OpenPocket/Imports`. It never deletes or overwrites. For split takes or older files, use mounted card import.

[Hardware results and limitations](docs/standalone.md) · [Local MCP commands](docs/automation.md#standalone-video)

## Make a take over USB

1. Mount the camera securely with space for the head to move. Connect a data-capable USB cable and choose **Webcam** on the Pocket. Use a single Pocket 3. The app ignores unrelated cameras. Grant camera access when prompted.
2. Wait for the live resolution in the toolbar. Start with **4K / 30 fps**. Click the microphone at the top left of the preview or choose **Capture** to select an input. New installs start with **Video only**. A directly paired Mic 2 uses **Pocket 3 · USB audio**. A separate receiver must appear as its own input. Check the meter and use headphones before enabling monitoring.
3. In **Frame**, drag and hold the joystick to aim. Release it to stop requesting steps. Use arrows for one step. In Manual, grab a subject in the preview and drag it toward its new position. Release to stop sending targets. Drag scale is approximate. Sliders set absolute positions. **Home** asks before moving to the device default. Scroll over the preview or use ⌘= and ⌘− to zoom. Use ⌘0 in Frame to reset zoom. Click the preview to inspect sharpness and click again or press Escape to return. This only magnifies the monitor. The readout shows raw camera units. If directional controls run backwards, use **Direction**. Rotate and mirror affect the preview independently.
4. Let the head settle, then click **+** in **Scenes** or press ⌘S. Name the shot. Click its number to recall it. Click **Scenes** for the full thumbnail strip. Set **Recall (sec)** to zero for a direct move or a positive duration for an eased physical transition. Right-click it to rename, delete or add a motion keyframe. Use ⌥1 through ⌥9 for the first nine scenes. The original ⌘ shortcuts also work. **Restore on connection** is opt-in and can move the camera immediately on launch or reconnect. Keep the same mount and orientation. Check the live image against the thumbnail, especially after power cycling.
5. For a move, add positions in order and enter seconds per leg. Playback starts at the current pose. ⌘. cancels further commands. The camera may finish its last step.
6. Open **LUTs** for built-in previews, strength and import. Choose a unit-domain Rec.709 3D `.cube`, opaque 8-bit PNG atlas or the separate **Hald PNG** option. OpenPocket remembers your selected profile and keeps imported copies under `~/Library/Application Support/OpenPocket/LUTs`. Use the menu beside a copy to rename or remove it. Under **Adjust → Mac adjustments**, tune the preview’s temperature, exposure, highlights, shadows, vibrance, contrast, saturation and radial distortion. **Histogram** shows dark pixels on the left and bright pixels on the right. Height shows relative pixel counts for each color. Peaks pressed against an edge can mean lost detail. **Clipping warnings** mark saturated highlights red and black pixels blue. **Focus peaking** marks contrast edges green. These aids stay off the recording. **Compare original** bypasses grading on the monitor. These are software operations. **Apply look to recording** is off by default. Choose it before recording. Preview rotation and mirroring never change the file.
7. Press the red record button (⌘R). An optional **Capture → Start delay** gives you time to get into position. During the countdown, press ⌘R again or click the countdown to cancel. While recording, press ⌘P to pause or resume and ⌘R to stop. Use the menu-bar camera icon for controls in other apps. Right-click the last-take button to record another file or move the last one to Trash after confirmation. Use the last-take button to reveal the file or ⌘O to open the recordings folder. Files default to `~/Movies/OpenPocket`. Review the drop count, longest frame gap and audio before dismantling your setup. Prefer stopping before disconnecting USB.

### Change settings on the camera

Keep USB in Webcam mode for video. Open the gimbal menu, choose **Find nearby cameras**, select your Pocket and choose **Join** beside its name. Approve on the Pocket if requested. Allow Bluetooth and Local Network access. macOS can also require Location access to identify Wi-Fi networks. OpenPocket never requests coordinates. Alternatively, join the Pocket network in macOS and choose **Connect Wi-Fi control**.

Check the connected camera name before enabling **Auto-join with USB**. This switches the Mac’s Wi-Fi to that Pocket on launch or USB reconnection. Use Ethernet if you need continuous internet. Turn the option off to stop future automatic joins. Disconnecting control leaves macOS on the current network.

Under **Adjust → On the Pocket**

- Check the reported ISO and shutter speed. In Auto exposure, use **Compensation** to adjust the camera in thirds of a stop. Choose **Manual** to set **ISO** and **shutter speed**. The shutter menu excludes exposures longer than the current frame interval.
- Move the manual white balance slider and click **Apply** to send the chosen temperature. **Auto** returns control to the Pocket. “Saved manual” is the last manual setting, even while Auto is active.
- Wait for camera confirmation. Click **Refresh** after changing settings on the touchscreen or if readings are missing. Check the Pocket before relying on an unconfirmed change. Disconnect Wi-Fi control in the gimbal menu and rejoin your usual network when done.

Camera changes affect incoming video, including clean recordings. Reset in **Mac adjustments** only resets software effects. [Tested settings and limits](docs/pocket3-controls.md#camera-settings-over-wi-fi-while-usb-is-live).

### Track a subject from the Mac

1. Keep the Pocket 3 in Webcam mode over USB and leave the gimbal clear. Connect as described [above](#change-settings-on-the-camera).
2. Check the camera name and select **Pocket** in the gimbal menu. ⌘T toggles between Pocket and Manual. In Manual, dragging moves the camera.
3. Drag from one corner of the subject to the opposite corner in the live image. The white rectangle is your selection. Release to send it to the Pocket. A green box follows the coordinates the camera reports. **Track center** can pick the background if your subject is off center.
4. Choose **Stop tracking** and check for idle before disconnecting or switching back to Manual. Disconnecting alone can leave the camera following. Rejoin your usual Wi-Fi when finished.

**Without Wi-Fi**, choose Pocket and double-tap the subject on the camera. For a live box, first use **Pocket → Find nearby cameras** to connect Bluetooth. Tap outside the target on the camera to stop. [Setup limits and hardware results](docs/camera-tracking.md).

**Viewfinder.** Open **Histogram** or **Adjust** directly over the monitor. The joystick sits above the framing controls when there is room and the Frame inspector is closed. ⌥⌘I hides or reveals detailed controls. ⇧⌘F clears monitor overlays.

**Pocket mic controls.** Open **Microphone settings → Pocket audio · Wi-Fi** for Mono/Stereo, **Mute Pocket mic** and **Pocket gain** (−12 to +12 dB). Mute and gain appear with a compatible transmitter report. They change the camera audio upstream of Mac apps. For a directly paired Mic 2, leave the input on **Use Pocket audio**.

**Mac mic controls.** **Mute Mac recording** and level change Mac recordings and headphone monitoring. Meters show the original input. With audio selected, **Auto-switch DJI receivers** prefers a single recognized Mac receiver, restores the previous input on disconnect and uses Pocket audio when a preferred device goes missing. This is on by default. Turn it off to require explicit selection. Input changes wait until the take finishes. Video only stays off. A directly paired transmitter uses the Pocket audio route throughout.

**Codec and storage.** Start with HEVC for smaller files. Choose H.264 for compatibility or ProRes 422 for editing on fast storage. The short [UHD ProRes test](docs/evidence/production-controls.txt) used about 71 MB/s. ProRes cannot recover detail lost in the webcam stream. Remaining recording time appears once the movie grows on disk. It estimates Mac disk capacity at the observed rate, which can change during a take.

**Hands-free recording.** Enable **Capture → Hand gestures** for a test. Hold index and middle fingers up for one second to start. Lower your hand, then hold an open hand to stop. Experimental detection can miss cues or trigger unexpectedly. Verify the record indicator and keep ⌘R available.

**Local automation.** Enable **Automate → Local MCP** to let trusted clients running as your Mac user control the visible app, including physical moves and local recording. See the [tool reference and setup](docs/automation.md). The helper ships inside the app and needs no network service.

**Stills.** Press ⇧⌘S or click the camera button to save a full preview JPEG in the recordings folder. The still includes preview orientation and the currently displayed look. Guides and the focus-check crop stay out of it.

**Monitor.** Use the grid menu for thirds, a center mark or a vertical 9∶16 crop guide. These overlays stay out of recordings and thumbnails. Pin the window to keep it visible above other apps. ⇧⌘F toggles focus mode. ⌥⌘I toggles the inspector. The inspector moves below the preview when that makes better use of the available space.

**Mounted card import** copies MP4, MOV, M4V and LRF files to `~/Movies/OpenPocket/Imports`. Choose a DCIM folder or mounted card. Automatic import remembers a removable local volume's UUID and runs on mount or app launch. It skips identical files, reports conflicting names and leaves originals untouched. For a separate transmitter backup, mount its storage and choose **Capture → Cards & Bluetooth → Import Mic 2 WAV files…**. This is a manual copy without automatic sync. For a wireless copy of the newest MP4, use the separate standalone Video importer.

**Privacy.** Presets, including JPEG thumbnails, are stored in `~/Library/Application Support/OpenPocket/Shots` as atomic JSON files keyed by a digest of the USB serial. Wireless scenes are saved separately in `~/Library/Application Support/OpenPocket/WirelessScenes` using a digest of the camera Wi-Fi name. Delete a position to remove its thumbnail. Preferences use the local defaults domain `org.openpocket.mac`. Bluetooth runs on request or for enabled auto-join. It supports pairing, network setup and status. OpenPocket stores a random local pairing ID and, for auto-join, the camera name and USB identifier. Optional Wi-Fi control communicates directly with the Pocket for status, tracking, camera settings, preview, recording and clip downloads. OpenPocket does not store Wi-Fi passwords. Missing telemetry can indicate that camera-side pairing is required. No data leaves the Mac through an internet service.

## Verify or develop

```sh
swift test
./Scripts/diagnostics.sh
.build/diagnostics/formats
.build/diagnostics/uvc
.build/diagnostics/uvc --extensions
.build/diagnostics/audio
```

The default tests skip physical hardware. The USB and format probes above only read controls and enumerate formats. The audio probe needs microphone permission. It reads two seconds from the Pocket alone, prints per-channel peaks, saves no samples and exits with an error on digital silence. To exercise the app's camera code with an actual Pocket 3, quit other camera clients and run the opt-in commands in the [checklist](docs/checklist.md). Those tests discard their recordings. The standalone capture tool instead leaves its explicitly named output file.

The package exposes a reusable `PocketKit` library. See [architecture](docs/architecture.md), [measurements and specifications](docs/interoperability.md), [static analysis](docs/pocket-analysis.md), [control design](docs/control-design.md) and [test logs](docs/evidence). Development and distribution use the [MIT license](LICENSE). Only Apple system frameworks and original code are linked. The public projects cited in the research are references, not bundled dependencies. FFmpeg is optional for independent file verification.

## Project

[MIT license](LICENSE) · [Contributing](CONTRIBUTING.md) · [Recording checks](docs/studio.md) · [Report a hardware result](https://github.com/Cachaza/OpenPocket/issues/new?template=hardware.yml)
