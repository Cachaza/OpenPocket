# What works on a Pocket 3?

| | USB Webcam | Video over Wi-Fi |
| --- | --- | --- |
| Record | On the Mac, up to 4K30 tested | On the card, 4K30 tested with a 720p preview |
| Save a shot | Thumbnails, shortcuts and keyframes | Thumbnails, zoom and optional camera settings |
| Track a subject | Tap the camera screen or add Wi-Fi to draw a box | Draw a box in the preview |
| Audio | Camera or Mac input, with headphone monitoring | Camera audio, level indicator and mute status |
| Colour | Preview a look or record it into the Mac file | Monitor with a LUT and keep the original on the card |

[Choose a recording mode](guide.md) · [Read the 20-minute test](studio.md#sustained-test-on-a-pocket-3) · [Check your setup](checklist.md)

## Test results by feature

These results come from one Pocket 3. **Verified** means a real hardware test. **Implemented** means there is working code and the stated checks are still pending. **Experimental** features need more testing or a specific setup. **Unavailable** features have no control in the app.

<details>
<summary>Wireless recording, camera settings and import</summary>

| Capability | Status | Boundary |
| --- | --- | --- |
| [On-camera SD recording](standalone.md) | Verified on one Pocket 3 | Standalone Video only. Two short landscape 4K30 D-Log M originals, HEVC Main 10 and AAC. Idle confirmed. 20-minute Normal colour run with tracking. 4K60 untested. |
| [Wireless monitoring](standalone.md) | Verified on one Pocket 3 | 1280 × 720 H.264 over direct Wi-Fi, including while recording to SD. No wireless audio monitoring. Rapid reconnection may need time for a keyframe or a retry. |
| Wi-Fi control | Partly verified | Bluetooth-assisted network join via MCP and automatic reconnection on app launch verified with an existing pairing and live USB. First-time pairing, camera cold boot and physical USB reconnection still need checks. |
| [Camera settings over Wi-Fi](pocket3-controls.md#camera-settings-over-wi-fi-while-usb-is-live) | Verified on one Pocket 3 | Auto/manual WB and Auto EV compensation confirmed and restored with USB 4K live. Manual ISO 50 ↔ 100 and shutter 1/100 ↔ 1/60 s confirmed. Manual ISO 50 ↔ 100 and shutter 1/50 ↔ 1/60 s also confirmed in standalone Video. Full ranges unverified. |
| Native camera colour | Partly verified | D-Log M and Normal confirmed by query and independent status. HLG untested. |
| Wireless import | Verified on one Pocket 3 | A short take imported automatically. A 7.63 GB long take imported on retry with the updated size parser. All 35,960 video frames and stereo audio decoded. Check older and split takes on the card. |
| Mounted footage transfer | Implemented | Filesystem tests cover copy, case preservation, deduplication, conflict, symlink and overlap. Manual Mic 2 WAV folder copy unit-tested. Real transmitter storage and card remount pending. |
| Bluetooth telemetry | Partly verified | The selected Pocket reported 81% and later 96% battery. Independent BLE probe received pairing approval. Live target stream confirmed. Recording state, extended SD and named ISO/shutter status tests use synthetic packets. No such live status verified. App telemetry still connects without initiating pairing. |

</details>

<details>
<summary>Aiming, tracking and saved shots</summary>

| Capability | Status | Boundary |
| --- | --- | --- |
| [Wireless aiming and ActiveTrack](wireless-framing.md) | Verified on one Pocket 3 | Absolute pan/tilt and return, target box aligned with a face, 5° of pan and confirmed stop. The [sustained test](studio.md) also logged lock during SD recording. Wireless keyframes are unavailable. |
| [Wireless presets](wireless-scenes.md) | Verified on one Pocket 3 | Saved thumbnail and native settings, restored zoom, changed the framing, quit and reconnected. Automatic restoration returned within 0.1°. Cross-day accuracy and camera power cycling need validation. |
| [Wireless lens](studio.md) | Partly verified | 1× to about 1.1× and back with camera readback. The camera acknowledged focus. Optical sharpness is unverified. |
| [Camera autofocus mode](studio.md) | Verified with USB Webcam and Wi-Fi | MCP switched AF-C → AF-S → AF-C with a live 3840 × 2160 preview. Both changes received an acknowledgement and matching lens feedback. Standalone Video, preset recall on hardware and optical accuracy remain unverified. |
| [Pocket 3 ActiveTrack](camera-tracking.md) | Operator verified on one camera | Drag a rectangle in Pocket mode over Wi-Fi or select on the touchscreen. Physical follow during USB 4K HEVC recording with audio. Stop confirmed idle. Paired Bluetooth alone did not start tracking. |
| [DJI target box](camera-tracking.md) | Verified on one setup | Live reports via Bluetooth and Wi-Fi, operator-confirmed alignment over Bluetooth, Wi-Fi status query and clear verified. Rotation and mirror mapping tested synthetically. |
| Grab preview to aim | Implemented | Anchor, zoom, clipping, rotation and mirror tested numerically. Physical scale and direction need a manual check. |
| Absolute PT, feedback, arrow buttons | Verified | App Left and preset recall plus direct two-axis trials. Mechanical full range, physical zero and signs in every orientation are unknown. |
| Joystick, wheel, keyboard and axis inversion | Implemented | AppKit surface, fine aim, drift rejection, changes in layout, fractional input, cancellation and zoom bounds unit-tested. Check joystick feel and scroll direction on hardware. No native relative PT or zoom advertised. |
| USB positions with thumbnails and restart | Verified | Local JPEG saved and reloaded after app restart, then recalled while recording. A real relaunch returned within 0.1° on reported pan. Save readiness now tolerates measured idle jitter. Visual retest pending. |
| Automatic last USB position | Verified in a new control session | Opt-in, serial and limits gated. Physical hot-plug, power cycle, remount and overnight accuracy unverified. No motor recalibration. |
| USB zoom | Verified with limitations | GET/SET works, 101 read 100 and 110 read 109. Raw scale only. |
| Out-of-bounds tilt | Implemented | Read −94.3° on a device with a −90° lower limit. Preserve monitoring and zoom, block storing invalid positions. Recovery needs a repeat test. |
| Keyframes and timed recall | Partly verified | A one-degree pan keyframe and return matched both readings during local UHD recording. Eased preset recall shares the motion engine. Longer trajectories, motor timing and smoothness unverified. Sequence is session-only. |

</details>

<details>
<summary>USB capture and video formats</summary>

| Capability | Status | Boundary |
| --- | --- | --- |
| Automatic discovery and live preview | Verified | The app found one 2ca3:0023 alongside another webcam and received UHD. Hot unplug and replug remain manual checks. No latency benchmark. |
| Sensor controls and readings | Unavailable on tested USB path | No advertised focus, exposure or WB control and no EXIF readings. Two 16-byte extension selectors are unidentified. Use the separate Wi-Fi path below. [Probe details](pocket3-controls.md). |
| Other modes | Implemented / limited | UHD, HD, HD portrait and 720p modes based on 420v enumeration. Alternate rates and portrait composition need testing. UHD 2vuy 60 produced no frames. No 4K60 option. |
| HEVC recording | Verified short takes | Clean and graded UHD at nominal 30. Decoded stereo audio after unmute. [669 frames decoded](evidence/production-controls.txt) in the disk test. Startup gaps and sustained sync still need checking. |
| ProRes 422 | Verified short take | UHD with nonzero stereo audio, 63 decoded frames, 200 ms largest gap. Sustained disk performance unqualified. |
| H.264 and pause/resume | Verified for short video | Graded UHD with a pause decoded. A separate synthetic stereo pause test preserved both tones. Real speech sync and long takes remain unverified. |
| Recording delay and quit | Verified | Cancelled a countdown, then recorded with a delay and quit during a take. [All 139 frames decoded](evidence/quit-during-recording.txt). |
| Remaining recording time | Partly verified | Mac estimate starts after observed MOV growth. Tested across two movie fragment intervals. Varies with scene, codec, other writes and disk space. |
| Menu-bar actions, stills, last take and storage | Implemented | JPEG preview, menu-bar controls, record another file, confirmed move to Trash and folder capacity. No destructive in-place restart. Manual workflow checks outstanding. |

</details>

<details>
<summary>Microphones, levels and headphones</summary>

| Capability | Status | Boundary |
| --- | --- | --- |
| Pocket 3 USB audio with direct Mic 2 pairing | Verified mix | Camera mute explained [initial silence](evidence/controls-audio.txt). [Both channels had signal](evidence/production-controls.txt) after unmuting. Transmitter isolation and stereo separation unverified. |
| Direct Mic 2 source estimate | Verified on one setup | Transmitter on/off/on changed dual mono to stereo and back. A live Media test classified the reconnected mic. [Measurements](mic-and-wireless.md). USB alone cannot identify pairing or mute. |
| [Camera audio over Wi-Fi](pocket3-controls.md#wireless-microphone-and-channel-controls) | Verified on one Pocket 3 with one Mic 2 | Camera mute and USB signal, 0 → +1 → 0 dB gain, Stereo → Mono → Stereo readback. Operator reported ±12 dB endpoints. Other configurations unverified. |
| Wireless microphone indicator | Partly verified | The indicator responded to mute and unmute. A brief mute during recording left a timestamp in the window and MCP. No calibrated scale or wireless playback. |
| Mac mute and input level | Verified for recording | Real UHD clip decoded signal, silence, then signal. Meters report pre-mix audio. Gain scales from silence to unity. Headphone monitoring needs a listening check. |
| Receiver switching and fallback | Implemented | Automatic receiver preference, manual override and previous input restoration unit-tested. A separate USB DJI receiver and mid-take unplug behavior remain unverified. |

</details>

<details>
<summary>Preview, focus aids and colour</summary>

| Capability | Status | Boundary |
| --- | --- | --- |
| Independent mirror and quarter-turn rotation | Implemented | Transformed preview and thumbnail path ran during UHD tests. Visual orientation was not reviewed. |
| Monitor layout, pin, focus and guides | Partly verified | Native accessibility confirmed rotation-aware panel placement and focus mode. Thirds, center and portrait guides are preview-only. Visual alignment and pinning need manual checks. |
| RGB histogram | Tested on Metal | Shared RGB scale, known color bins and rendered peak heights checked with a synthetic ramp. Measures monitor values. |
| Monitor focus check | Implemented | Click a point to magnify the monitor. Tested crop and edge math. No lens command. |
| Viewfinder controls and scenes | Partly verified | [Live app check](evidence/mic-switch.txt) opened the microphone and Adjust popovers, toggled recording mute and cancelled Save scene. Native control sizes verified. ⌥1–9 and ⌘1–9 share positions. Physical shortcut recall and visual legibility need manual checks. |
| LUT, color, distortion | Partly verified | Parser tests and Metal warp plus exposure recorded and decoded. LUT rendering/color accuracy unverified. Manual radial correction requires Metal dynamic libraries. Built-in Core Image styles, blend strength, white balance, shadows, highlights, vibrance, original comparison, PNG tile ordering and RGB histogram. Built-in sample rendering, copied LUT library, atlas and Hald ordering, and sRGB histogram bins tested. No calibrated lens profile. |
| Clipping and focus peaking | Implemented | Monitor-only warnings and green edge overlay. MCP switch confirmed in UI. Visual accuracy unverified. Cannot operate the lens. |
| Automatic D-Log M monitor | Implemented | Requires a user-supplied conversion. Synthetic render test passes. Compare with an editor before relying on colour. |

</details>

<details>
<summary>Automation, gestures and virtual camera</summary>

| Capability | Status | Boundary |
| --- | --- | --- |
| Hand gesture recording | Experimental | Vision observed an open hand. Neither held trigger passed the live test. Updated hold logic unit-tested only. Off by default. |
| Local MCP | Partly verified | Packaged stdio helper, GUI state changes, status and Mac record/pause/resume/stop exercised. [34 tools](automation.md), including opt-in JPEG previews with `get_frame`. Two calls to the packaged helper during 3840 × 2160 USB preview returned decodable 1280 × 720 images with different frame IDs. Wi-Fi frame export has synthetic coverage only. Profile selection and strength verified in both directions. Protected aim rejected. Wi-Fi reconnect, camera settings, SD start/stop and latest clip import exercised. Other controls need further coverage. |
| Virtual webcam | OBS path verified with synthetic frames | OpenPocket’s CMIO sender → OBS Virtual Camera 32.2.1 → independent FFmpeg capture at 1920 × 1080. The separately provisioned OpenPocket Camera extension compiles but has not been activated. Live calls, audio routing and contention need checks. |
| Lens calibration | Implemented | Automatic black/white edge and three-point manual fit. Synthetic warp recovery, clean edge and ambiguous input tests. Real chart accuracy unverified. |
| [One-shot framing](camera-tracking.md#one-shot-framing-test) | Partly verified | With 4K USB live, DJI locked and released a target over Wi-Fi. OpenPocket adjusted tilt by 6° and confirmed position. No zoom change was needed. Subject identity, composition, travel limiting on hardware and standalone Video still need checks. |
| Other Pocket models | Unavailable | Explicit single-model matching prevents accidental writes to unrelated devices. |

</details>

## Remaining reference differences

Comparison against [Pocket+ Free and Pro](https://pocketplus.app/free-vs-pro/). Additional gaps include a verified front/back flip, physical receiver qualification, physical lens calibration accuracy, localized UI and activation of our separately provisioned camera extension. Use the matrix above for actual status. A scene shortcut, guide or face detector alone does not establish parity.
