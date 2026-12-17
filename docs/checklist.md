# Hardware checklist

Use a known-good data cable, adequate free disk space and a secure mount with full head clearance. Keep other tracking apps and the camera's ActiveTrack off during baseline tests. Do not rely on an untested recording path for an irreplaceable take.

## Before you press Record

- [ ] Check the camera has room to turn. Confirm the preview is live and the right microphone is unmuted.
- [ ] Check where the file will go and how much space is left. Record a short clip and play it back with sound.
- [ ] If using tracking, lean sideways. Confirm the camera follows you and the box stays on you.

For a first recording, use the [recording guide](guide.md).

## Hardware tests

<details>
<summary>USB Webcam setup</summary>

- [ ] Note camera model, firmware, macOS build, cable/dock, camera orientation, lighting and microphone. Mark the mount and a fixed object at the edge and center of the intended composition.
- [ ] Choose Webcam on the camera. Confirm **Pocket 3 · 3840 × 2160 · 30 fps** and a moving preview. With no Pocket, expect a connection message. A second non-DJI webcam must never receive control writes.
- [ ] Test one arrow step in each direction and check the reported position. Check drag direction, preview mirror and rotation independently. Use the Direction controls if needed. Avoid the mechanical stops.
- [ ] Drag the stick gently, then farther. Release it, change inspector tabs and switch applications. Confirm the head stops after the last requested step. Check scroll zoom and ⌘0. Test guide alignment while rotating the monitor. Verify that focus mode keeps the recording controls usable.
- [ ] Set a start delay, cancel once, then let it run. Confirm the timer starts at capture and the file excludes the countdown and guides.
- [ ] Save a named position, move away and click the thumbnail. Compare the live frame against the reference marks. Write down pan, tilt and raw zoom before and after. A near match is a tolerance check, never proof of identical framing.
- [ ] Quit, reopen, and check the thumbnail and manual recall. Enable automatic restore only after this succeeds. Move away with the app closed and reconnect the same camera. Check that the intended shot returns. Repeat after a full camera power cycle and on another day without shifting the mount. Then test a changed posture separately.
- [ ] Choose the intended microphone, check the meter, monitor through headphones, and record a clap. Check the actual file's audio track, playback channel balance and synchronization at both ends. Repeat with a different microphone and verify that loss of the selected input is visible.
- [ ] Record for the length of a real session. Recall positions and play keyframes while recording. Check for gaps, drift, overheating, unexpected orientation, low disk space and time to finalize. Review actual sharpness, color, cadence and A/V sync. No duration or dropped-frame guarantee has been established.
- [ ] Compare clean and graded recordings of the same chart. Test a known identity cube first. Inspect black and white levels, saturated patches, radial correction, portrait crop and preview-only transforms.
- [ ] Select Pocket with ⌘T and double-tap a face on the Pocket screen. Check native follow with USB preview. Check optional [Bluetooth status and target box](camera-tracking.md). Tap outside on the camera before switching back to Manual.
- [ ] With internet available over Ethernet, select the Pocket over Bluetooth, join from the app and verify its name. Enable Auto-join with USB. Relaunch from a different network, reconnect the USB cable and then try a camera cold start. Check Wi-Fi control, camera name, USB frames and audio each time. Disable auto-join and check that OpenPocket leaves Wi-Fi alone.
- [ ] Keep USB live, join the Pocket Wi-Fi in macOS, connect Wi-Fi control and check the camera name. In Pocket mode drag corner to corner around an off-center subject. Check the white selection, green camera-reported box and physical follow. Repeat with mirroring and rotation.
- [ ] Record locally while following. Decode the file and review cadence, audio and sync. Stop tracking and confirm idle before disconnecting. Verify Manual drag and scene recall only with the gimbal clear.
- [ ] Repeat after power cycling the camera and relaunching the app. Document any pairing prompts or need to wake the access point. Restore normal Mac Wi-Fi.
- [ ] On expendable footage, check quit during recording, unplug and restart, permission denial, a full output disk and a locked or missing output folder. Inspect the previous file and recovery message.
- [ ] On a disposable mounted card, test manual and automatic import. Confirm duplicates skip, conflicting names are reported, unrelated cards stay untouched, and originals remain intact.
- [ ] Optional BLE testing requires a paired/advertising device. Compare the last reported battery and recording state with the camera. No status is an unresolved connection, not 0% or idle. Bluetooth alone does not provide SD control.
- [ ] With the head clear and Wi-Fi connected, select a centered subject and click Auto frame. Confirm the Pocket releases tracking, framing holds, feedback settles and manual control returns. Repeat with a selected target in Video. Test cancellation, partial travel and a lost connection.
- [ ] Calibrate at a fixed zoom using an off-center horizontal black/white boundary. Compare a different straight edge against the grid before and after. Reopen, use saved and verify no match at another zoom. Check the ungraded SD file.
- [ ] Start sharing to OBS Virtual Camera, select it in a video client and verify a processed preview without the overlay. Stop sharing and confirm no new preview frames arrive. Test USB and standalone Video separately.
- [ ] For a provisioned CMIO build, verify the signing identities and sender access policy, approve the extension, enable sharing, open OBS and select OpenPocket Camera. Compare orientation and delay. Stop sharing and confirm no further frames. Test client restart and contention before distribution.

</details>

<details>
<summary>Pocket settings and histogram</summary>

- [ ] With USB live and Wi-Fi connected, verify the camera name. Note the original exposure mode, compensation, WB mode and remembered manual temperature. Confirm ISO and shutter against the Pocket where available.
- [ ] In Auto exposure, move compensation one step and back. Verify the camera readback after each change. Apply a supported manual WB, restore the original manual value, then restore Auto if originally enabled.
- [ ] In Manual, note stored ISO and shutter. Change one at a time, confirm feedback and restore both before restoring exposure mode. Compare the app and MCP status after each change.
- [ ] Between takes with one Mic 2, note channel mode, mute and gain. Check Pocket mute against USB signal while Mac mute is off. Change gain one step and restore. Verify channel readback and restore all initial settings. Check for stale values after disconnecting the transmitter.
- [ ] Change settings on the touchscreen and use Refresh. Disconnect Wi-Fi and verify stale readings disappear. Confirm Mac adjustments still work without changing the camera.
- [ ] Compare the histogram before and after a Mac exposure correction. Check edge peaks against clipping warnings. Reset the correction before recording.

</details>

<details>
<summary>Direct Mic 2 and monitor checks</summary>

- [ ] Start with the camera idle. Verify the wireless link and volume bar on the Pocket. Unmute on the Osmo itself and speak into the transmitter. Connect the camera in Webcam mode and select **Capture → Use Pocket audio**. The meter should show 48 kHz and two channels. Check both readings. A flat meter is a failed check.
- [ ] Leave the Osmo unmuted. Compare the meter with the transmitter muted and unmuted. If both channels stay at −∞, compare with the transmitter off and the Pocket’s internal microphones. Check the same input in macOS Sound settings and in the independent audio diagnostic. Do not rely on USB audio until a test file plays back. Use a separate powered DJI receiver if available or select a verified external microphone.
- [ ] Start with silence. Check that the warning can be cancelled. With auto-switch off, disconnect the selected input and verify new takes are blocked. With it on, verify the fallback banner and preferred input restoration. Never assume a disconnected input is still delivering sound.
- [ ] Click near each preview edge with mirror and rotation enabled. Check the enlarged region. Press Escape and compare the movie and a ⇧⌘S still. Use a known chart to compare the histogram and clipping with original and processed previews. Import cube, atlas and Hald profiles. Verify selection across restart, rename, removal and clean versus baked takes.
- [ ] Record speech on each side of a pause. Compare sync and channel balance, including headphones, at the beginning, after resuming and at the end of a full-length take. Check that the menu-bar state follows the Mac recording separately from any camera recording.

- [ ] With the camera unmuted, speak with one transmitter on, off, then on again. Check the estimated source after two seconds of consistent sound. Test camera mute separately. Verify local mute leaves the input meter working and silences the recorded file.
- [ ] If available, connect a USB DJI Mic receiver while idle and verify the previous route returns on removal. Test manual override and Video only. Disconnect during a disposable take and check the warning, file finalization and audio gap.

</details>

<details>
<summary>Controls for a solo take</summary>

- [ ] Save two nearby scenes using ⌘S. Recall with ⌥1 and ⌥2, then compare against their thumbnails. At rest, check **Save scene** stays enabled despite small feedback jitter. While jogging, confirm it disables. Test instant recall and timed recall on nearby presets. Compare the last reading and thumbnail after a reconnect.
- [ ] On the Pocket, check focus mode and disable Product Showcase if it keeps preferring foreground objects. Click to inspect your eyes. Compare peaking and clipping overlays with the unmodified file.
- [ ] Enable hand gestures for a disposable test. Hold index and middle fingers up for one second, verify actual start, lower your hand and hold an open hand to stop. Confirm that incidental movement does not start a take. Disable gestures when done.
- [ ] Check the Mac remaining-time estimate once the file grows. Compare codecs on your target volume and verify a sustained take with sound before choosing ProRes.
- [ ] In Cards & Bluetooth, select your camera and compare battery with its screen. Treat missing values as unknown. Mount the transmitter as storage separately and compare a copied WAV with the original.
- [ ] With Local MCP enabled, verify `get_frame` fails while **Share preview frames** is off. Enable it and check the returned JPEG against the USB preview, then Wi-Fi. Check rotation, mirroring, colour and the Activity entry. Disconnect and confirm the last image cannot be retrieved.
- [ ] Run the [MCP monitor test](automation.md). Verify the window follows the client. Disable Local MCP and confirm calls fail. Check the Mac recording state separately.
- [ ] While protected, confirm that drag, wheel, arrows, scene shortcuts, MCP aim and auto-restore never request a move. After returning to Manual, drag a subject right, then back, including at a higher zoom. Check rotated and mirrored views. Stop if movement is unexpected. Never resist a motor.

</details>

<details>
<summary>Repeat the automated evidence</summary>

Run from the checkout with OpenPocket closed. The tests below use the webcam and discard the temporary MOV and thumbnails. They never turn on microphone monitoring.

```sh
swift test
./Scripts/diagnostics.sh
.build/diagnostics/audio
.build/diagnostics/uvc --extensions
OPENPOCKET_HARDWARE=1 swift test --filter HardwareTests.testPocketSession
OPENPOCKET_HARDWARE=1 OPENPOCKET_AUDIO=1 swift test --filter HardwareTests.testPocketMedia
OPENPOCKET_HARDWARE=1 OPENPOCKET_MIX=1 swift test --filter HardwareTests.testPocketMedia
OPENPOCKET_HARDWARE=1 OPENPOCKET_PRORES=1 OPENPOCKET_AUDIO=1 swift test --filter HardwareTests.testPocketMedia
OPENPOCKET_HARDWARE=1 OPENPOCKET_GROWTH=1 swift test --filter HardwareTests.testPocketMedia
OPENPOCKET_HARDWARE=1 OPENPOCKET_H264=1 OPENPOCKET_BAKE=1 OPENPOCKET_PAUSE=1 swift test --filter HardwareTests.testPocketMedia
OPENPOCKET_HARDWARE=1 OPENPOCKET_BAKE=1 OPENPOCKET_AUDIO=1 swift test --filter HardwareTests.testPocketSession
```

For recognition only, run `OPENPOCKET_VISION=1 swift test --filter HardwareTests.testHandsAndFaceObservation`. Stay in frame and hold each sign, lowering the hand in between. The probe observes both cues without starting a recording. It fails unless a face and both held cues are observed during the same diagnostic window.

These additional runs **move the gimbal**. Keep it clear, avoid touching it and stay present. The first changes both PT axes by one advertised step. The second changes pan and asks a fresh app control session to read and restore the saved pose. The third tests a pan keyframe and return. An unplug or process kill can prevent restoration.

```sh
OPENPOCKET_HARDWARE=1 OPENPOCKET_MOVE=1 swift test --filter HardwareTests.testPocketSession
OPENPOCKET_HARDWARE=1 OPENPOCKET_AUTORESTORE=1 swift test --filter HardwareTests.testAutomaticRecallWithNewControlSession
OPENPOCKET_HARDWARE=1 OPENPOCKET_KEYFRAMES=1 swift test --filter HardwareTests.testSingleStepKeyframesAndReturn
```

</details>

<details>
<summary>Standalone probes</summary>

The following path is separate from the GUI. Select an unused filename for each MOV. Local files remain until you remove them. Camera permission may be attributed to your terminal or IDE.

```sh
./Scripts/diagnostics.sh
probe="$PWD/.build/diagnostics"
"$probe/formats"
"$probe/uvc"
"$probe/capture" trial.mov "$probe/uvc"
"$probe/capture" observe.mov "$PWD/Diagnostics/observe.sh" "$probe/uvc"
./Diagnostics/verify.sh trial.mov
```

`verify.sh` uses ffprobe and ffmpeg on PATH, checked with FFmpeg 9.0.2. It reports frame counts, tags, timing gaps and monotonicity. Check that decoded and written counts agree and both nonincreasing counts are zero. `observe.sh` reads the stream commit and samples controls over the same nominal 20-second window used for the 2vuy trial. The streaming interface has no useful commit before starting capture.

For movement testing only, append `--move-return`, `--zoom-return` or `--zoom-tenth-return` to the capture invocation whose last argument is the uvc tool. These command a reported PT step, one raw zoom step or one tenth of the base zoom value and attempt restoration. For the read-only UHD 60 diagnostic, use `"$probe/capture" uyvy.mov "$probe/uvc" --uyvy`. This timed out on the tested Mac. Confirm 420v recovery afterwards. No diagnostic launches or depends on Pocket+.

</details>

<details>
<summary>Standalone Video and SD recording</summary>

- [ ] Select ordinary Video, check format and free card time on the Pocket, unplug USB and join the Pocket network. Confirm the preview moves. Verify the app labels preview and SD formats separately.
- [ ] With the head clear, note both wireless angles. Choose Aim, move one degree and return. Verify feedback. Check drag direction, mirroring and rotation.
- [ ] In Track, draw a box around your face and lean sideways. Confirm the green box follows the face, manual movement is locked and Stop tracking returns to idle. Check again during a test SD take before relying on it.
- [ ] Note the profile, stored manual exposure values, WB and EV before testing. Change one value at a time. Check on the Pocket. Restore manual values before returning to Auto.
- [ ] Check the camera mic and make a short test take. Verify Recording, advancing seconds and remaining capacity. Stop, wait for Idle and verify playback on the camera. The wireless preview itself is silent.
- [ ] Import the latest SD clip. Review video, audio, sync and colour. Check that the SD copy remains and duplicate import cannot overwrite the local file.
- [ ] Reconnect promptly and after camera power cycling. If status is unknown during a take, check and stop on the camera itself. Qualify 4K60 and sustained recordings separately before relying on them.

</details>

<details>
<summary>Repeatability and sustained recording</summary>

- [ ] In **Automate**, save a framing and a second scene with camera settings. Change zoom, exposure and gain, recall and compare the thumbnail edges and camera readbacks. Test reconnect, relaunch and a next-day camera power cycle with automatic restoration enabled on a secure mount.
- [ ] With Wi-Fi connected and tracking idle, note the autofocus mode. Switch it in Record and verify the Pocket screen and `get_camera_settings.focusMode`. Restore it with `wireless_lens` and check for confirmed readback. Repeat in USB Webcam and standalone Video. In Video, recall a preset with the other mode, then restore the original.
- [ ] Alternate a near and a distant textured subject. Check sharpness in a full-resolution original after selecting each focus point. Repeat with mirror and rotation.
- [ ] Import a compatible D-Log M conversion cube under **Adjust**. Switch between Normal and D-Log M. Check that the conversion engages only for D-Log M and that the original stays flat.
- [ ] Test speech, silence and mute separately. Verify audio in the original. A wireless camera indicator cannot establish audio quality.
- [ ] Turn on **Import latest clip after recording**. Record with tracking, confirm idle and compare imported duration against the entire take. Inspect all card segments. Review audio sync near both ends. Test again at the longest intended duration with space, battery and temperature checked.

</details>
