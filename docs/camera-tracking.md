# ActiveTrack while recording over USB

For ordinary Video with USB unplugged, see [wireless framing and ActiveTrack](wireless-framing.md).

## Select the target on the Mac

Keep USB video live and the gimbal clear. Use [Bluetooth-assisted joining](guide.md#change-settings-on-the-camera) or join the Pocket’s Wi-Fi in macOS and choose **Tracking → Connect Wi-Fi control**. Allow Local Network access. Verify the camera name and choose **Pocket** in the gimbal menu. Manual mode reserves drags for reframing.

Drag between opposite corners around a subject. The white selection becomes a request on release. The green overlay comes from the Pocket. Check that the box stays on the intended subject as they move. **Track center** sends a fixed rectangle and can acquire the background. Click once to exit magnification before drawing. Disable radial correction or hold **Compare original** for undistorted coordinates. OpenPocket clips to the image and requires both dimensions to cover at least 9% of the corresponding frame dimension, based on [OpenCine’s Mimo observations](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineCameraVocabulary/TrackingBox.swift#L4-L22). This is an application check, not a measured firmware limit.

Use **Stop tracking**, then **Check tracking** to confirm idle before disconnecting Wi-Fi control or returning to Manual. If the link drops, check the Pocket screen and tap outside the subject to stop it. Closing the link does not send a stop command. Rejoin the usual Mac network when finished.

### Verified on one Pocket 3 in Webcam mode

- An independent Wi-Fi probe received a successful selection reply, a locked status and 132 target updates before clear. The lock reply was `00 01 05 A0`. After clear the camera returned `00 00 05 A0`, retaining the selection ID. During a later center test the operator saw the box over the background. A lock confirms acquisition only.
- The operator then dragged a rectangle in the packaged app and confirmed follow. During a 20-second observation the Mac sampled a live target 181 times. UVC pan ranged from 45,360 to 169,560 and tilt from −13,680 to −4,320 in arcseconds, spans of 34.5° and 2.6°. These are sampled ranges. They do not measure targeting accuracy or the number of unique packets.
- While following, the app recorded about 3.2 seconds locally. Pan changed from 133,920 to 105,840 arcseconds during capture. FFmpeg decoded all 93 HEVC frames at 3840 × 2160. The file included 48 kHz stereo AAC. The app counted zero drops but the longest frame gap was 133 ms. This short test does not qualify sustained cadence or speech quality. The temporary clip was deleted. **Stop tracking** in the app returned the Pocket to idle and cleared the overlay.
- The initial investigation used a paired Bluetooth session, a manual network change and a separate TCP 7001 setup probe. The Swift app subsequently connected using UDP alone, including after leaving and rejoining the saved network without the helper. The Mac was returned to its original network. The camera stayed powered throughout. First use on an unpaired Mac, a cold camera start and other firmware remain unverified. A later build added [Bluetooth-assisted joining and opt-in reconnection](pocket3-controls.md#automatic-wi-fi-connection).

### Control transport

[Osmo Client’s datalink notes](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L176-L253) informed the independent Swift implementation in [PocketLink](../Sources/PocketKit/PocketLink.swift). [NWConnection](https://developer.apple.com/documentation/network/nwconnection) is restricted to Wi-Fi. The app checks the local subnet and opens a control session to `192.168.2.1:9004` over UDP. It validates the session, framing and DUML checksums, reads the camera network name with `07/07`, requires the Pocket 3 prefix and checks any selected Bluetooth name. This is a consistency check only. Verify that the Wi-Fi network belongs to your USB camera.

A selection uses `02/A6` followed by a separate `02/A5` query. The receiver uses Wi-Fi target reports while connected and suppresses duplicate Bluetooth reports. In Webcam mode the app uses USB video. [Standalone Video](standalone.md) uses a separate H.264 preview path. The [camera settings reference](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L395-L410) helped interpret `02/1F` returning `00 01 00` as automatic exposure at connection. A separate `02/29` probe returned `DF` in this mode. No shutter value was established. The initial tracking trial used no setting writes or SD recording. [Later tests](pocket3-controls.md#camera-settings-over-wi-fi-while-usb-is-live) confirmed camera WB and EV changes and a separate ISO and shutter report.

## Touchscreen and Bluetooth observations

During a 3840 × 2160 USB preview with Mac follow off, the operator double-tapped their face on the Pocket touchscreen. The camera drew a green target and followed the subject as they leaned sideways. The operator saw no target graphic in OpenPocket. The app continued reporting a live UHD stream and changing UVC pan/tilt feedback. This confirms camera-side follow on this setup. A pose change alone cannot identify a subject or establish a lock. We did not measure follow speed or accuracy.

[DJI’s FAQ](https://www.dji.com/osmo-pocket-3/faq) describes selecting a subject on the touchscreen and in Mimo. In OpenPocket select **Pocket** in the gimbal menu first (⌘T). This remembers a local movement lock, cancels pending motion, blocks manual and remote aiming, suppresses automatic recall and stops updates to the saved last position. A command already sent can finish. Double-tap the subject on the **camera**. To finish, tap outside the target on the camera before choosing **Manual**. ⌘. cancels Mac commands only. An unknown status never releases the lock.

### Live Bluetooth verification

After selecting the Pocket in the packaged app, the battery read 96% while USB was live. A single status GET initially produced no recognized reply. After selecting a face on the touchscreen with Bluetooth already connected, OpenPocket decoded live 02/89 target reports. The accessibility tree exposed a changing target rectangle, and the operator confirmed alignment over their face. We have not isolated whether the earlier query affected stream delivery. The subsequent query while pushes were arriving cannot establish independent GET support. A battery reading alone does not confirm tracking telemetry.

A Mac-only test while following produced a 3.200 s 3840 × 2160 HEVC track. FFmpeg decoded all 94 video frames and two-channel 48 kHz AAC without errors. The writer reported zero dropped frames and a longest gap of 100 ms. This short run does not establish uniform frame delivery. Audio was present but quiet (peak −42.3 dBFS, mean −62.2 dBFS). Speech level and the physical mic source were not established by this take. The test file was deleted after analysis. No SD command or Mac gimbal command was sent.

| During recording | DJI lock | UVC pan | UVC tilt | Mac movement lock |
| --- | --- | ---: | ---: | --- |
| First sample | Locked | 137160 | −21960 | On |
| Second sample | Locked | 135000 | −20160 | On |
| Third sample | Locked | 131400 | −20160 | On |

## Where the green box comes from

**Inference.** The camera appears to composite its tracking UI on the touchscreen independently of USB video. UVC pose and field of view cannot reconstruct the rectangle. The app does no face or group analysis for tracking. The optional Mac hand gesture recognizer controls recording only. Saved scenes are still local named positions. Recalling a scene commands the physical gimbal, without recognizing anything in the picture.

**Live pushes verified on both transports. Status replies verified over Wi-Fi.** [OpenCine’s wire notes](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/TrackingBox%2BDJIWire.swift#L30-L64) and [request definitions](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/Commands.swift#L334-L354) suggest separate DUML messages. OpenPocket validates length and CRCs and accepts these shapes:

| Message | Handling |
| --- | --- |
| 02/89 push | 23 bytes, five zero bytes and two tag bytes before normalized center X, center Y, width and height as little-endian Float32 values. Reject invalid numbers, crop to frame, then rotate and mirror with the monitor. |
| 02/A5 status GET | Selector 00. An acknowledged 00 01 indicates lock and 00 00 indicates idle. The trailing little-endian selection ID can remain nonzero after clear. Ignore speculative coordinates after the header. |
| 02/A6 target selection | Selection and clear worked over Wi-Fi in Webcam mode. Bluetooth did not acknowledge either operation. |

The box is a preview-only overlay. No box appears during magnified inspection or a radial warp that would invalidate its geometry. A live report expires after two intervals of the [reported 15 Hz stream](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/TrackingBox%2BDJIWire.swift#L30-L37), allowing one missing update. The last report stays labeled as historical. A lock report automatically protects the gimbal. Never infer idle from silence.

## Bluetooth reproduction and limits

Keep USB connected. In **Pocket → Find nearby cameras**, select your Pocket. This subscribes to FFF4 and FFF5 under FFF0. **Read tracking status**, when available, sends one status GET over FFF5. The app’s status check does not pair, select a subject or control recording. Compare the last report with a selection and cancellation on the touchscreen. Check subject movement, orientation and spatial alignment before trusting a box. Keep other DJI clients closed and confirm the USB feed stays live. See [Kaze’s GATT observations](https://github.com/brianmerchant/Kaze-for-DJI/blob/341a35de18493ff61f97c93b8b10161a7512aa36/docs/POCKET3_DUML_PROTOCOL.md#L141-L143) and [OpenCine’s BLE transport](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJIApple/DjiAppleBluetoothLink.swift#L25-L29).

The diagnostic can use a matching peripheral that the app already has connected. Run `Scripts/diagnostics.sh` then `.build/diagnostics/tracking 'exact Pocket 3 advertised name'`. Append `--query` to request status once. The diagnostic reports counts only. An initial command-line run had undetermined authorization and sent nothing. After the operator allowed Bluetooth, the diagnostic subscribed to both characteristics and received battery reports.

**Other clients.** [OpenPocketCine](https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/handbook/src/content/docs/devices/pocket-3/webcam.md#L103-L124) reports a Mimo timeout during USB use, followed by recovery after exiting USB and relaunching Mimo. The separate OpenPocket control session above worked alongside USB on this camera. Bluetooth reconnects and target alignment with other UVC crops require separate verification.

## Monitor behavior

- Manual drag uses two screen rays from a fixed starting position. A [20 mm equivalent lens](https://www.dji.com/osmo-pocket-3/specs) and a 36 mm reference width set an approximate scale. Reported zoom relative to minimum scales focal length. Firmware crop, digital zoom behavior and physical direction still need calibration. Output is rounded to advertised UVC steps and clamped to device travel.
- [Core Image histogram](https://developer.apple.com/documentation/coreimage/ciareahistogram) values were in linear light. A Metal probe with sRGB gray codes 0, 64, 128, 192, 255 returned bins 0, 13, 55, 134, 255. Applying the sRGB transfer before binning restored the original five codes. This scope describes the current monitor image before peaking, clipping paint and guides. It does not measure sensor exposure.
- [Pocket+ auto framing](https://pocketplus.app/features/auto-framing/) describes a host-assisted framing workflow. OpenPocket uses the Pocket’s target reports for one-shot framing. It requests a center target or takes the current DJI box, waits for idle after clearing it and computes one pose change. The intended subject height comes from the measured 166-point box at a 785-point wide 16:9 preview. Its upper third aligns with the upper thirds guide when travel permits. It does not identify a face on the Mac. [LUT workflow reference](https://pocketplus.app/features/lut/). OpenPocket uses its own Core Image looks and user-imported profiles. A flat image alone does not establish a log curve or justify applying a log conversion.

## One-shot framing test

The Pocket 3 started at −0.1° pan, −88.8° tilt and raw zoom 100. At that tilt the initial implementation rejected an unreachable −94.8° request. The revised planner limits movement to whole steps inside the advertised travel. A unit test covers that boundary. On the first retry at −88.8° DJI returned no target within the two-second command window. Tracking returned to idle and the pose remained unchanged.

With the 3840 × 2160 USB preview live, a separate MCP aim request raised the head to −82.8°. The next `auto_frame` call observed DJI lock, stopped tracking, waited for idle and commanded −88.8°. Feedback passed −85.9° and reached −88.8° with zoom unchanged. In a one-second follow-up, all nine independent UVC reads returned the original tilt and zoom. Eight read −0.1° pan and one read −0.2°, within the measured idle drift. No recording or image inspection was used. This confirms movement and release, not which subject was selected or how well it was composed.

## Earlier investigation of direct Bluetooth selection

### Reference check

The [Pocket+ tracking guide](https://pocketplus.app/features/face-tracking/) explicitly describes face detection with Apple Vision and moving the camera from the host. The Pocket+ 2.0.6 Mach-O also contains a face tracker, a Vision face rectangle reference and prompts about suspending app tracking when the Pocket takes over. Craft Anything stored-string evidence `ev_d54a5cede4d41d09b1123330a6283be1bf7ec770e895a978065c454467b2c1e3`. These observations explain the button without establishing any remote DJI ActiveTrack command in Pocket+.

### Reproducing the direct Bluetooth probe

Start with the head clear and a subject centered. Turn off ActiveTrack on the camera and enable **Pocket** in OpenPocket to inhibit USB moves. Run `.build/diagnostics/tracking 'exact Pocket 3 advertised name' --interactive` after building the diagnostics. When both FFF4 and FFF5 report a subscription, type `status`, then `counts`. Type `center` only if you are ready for physical movement. It sends one selection. Compare the Pocket display with fresh target reports, then type `stop` to send a clear request. Each request resets the counts. End with `quit`. If tracking remains active, tap outside the subject on the Pocket. The diagnostic has no pairing or Wi-Fi side effects. It can reuse a connected peripheral. The separate pairing experiment below used a local test identity and is outside this diagnostic.

### Native target experiment on this camera

**Protocol.** [OpenCine’s command definitions](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/Commands.swift#L334-L354) label the outbound rectangle as origin and size. Its [actual caller](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJIApple/DjiAppleSubjectTracking.swift#L128-L136) and [coordinate documentation](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineCameraVocabulary/TrackingBox.swift#L4-L8) specify center coordinates. The independent encoder uses the latter. The target rectangle used in the test was centered and sized from a previous aligned 141 × 166 point target on a 785 point wide 16:9 preview. This is a geometric test region, with no face analysis.

**Observed.** With the operator centered, ActiveTrack off, Mac movement locked and 3840 × 2160 USB live, a separate CoreBluetooth probe subscribed to FFF4 and FFF5 on the selected camera. The 34-byte selection frame fit the reported 512-byte no-response write capacity. We tested the following stages.

| Stage | Result |
| --- | --- |
| Direct FFF5 status, selection and clear | Regular camera and battery pushes continued. No recognized 02/A5 or 02/A6 reply and no 02/89 target stream. |
| Enable FFF4 with 01 00, then session wake and repeat | The GATT write succeeded. No tracking response. |
| [Normal Bluetooth pairing](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L105-L135) with a fresh app identity | 07/45 returned 00 02, the camera requested approval, 07/46 carried 01, and the next pairing check returned 00 01. |
| Paired session with keepalive, tracking status, selection and clear | No recognized reply, target stream or corresponding change in UVC pose beyond idle drift. Separate read-only exposure mode and audio status probes also returned no recognized reply. |

The probe sent no recording commands and made no network changes. A successful GATT write or pairing exchange cannot establish that the camera accepted a tracking command. Since no new lock was detected, these trials also cannot demonstrate cancellation of a live target.

**Interpretation after the Wi-Fi trial.** The Wi-Fi link was sufficient on this setup. Whether it is strictly necessary remains open. [OpenCine’s command exchange](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJIApple/DjiAppleControlExchange.swift#L410-L429) routes live controls to a datalink, and [lib-osmo-ble](https://github.com/yigitkonur/lib-osmo-ble/tree/021e96c2bec7e9a2a81296292545bc1ee432af49) reports a similar limitation for motor commands. A firmware or mode restriction, command routing, session state and selection geometry remain possible explanations. Do not equate loss of notifications with confirmation that the Pocket stopped following.
