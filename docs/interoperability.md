# Pocket 3 interoperability investigation

## Decision

Use **AVFoundation for capture and a separate IOKit VideoControl handle for PTZ**. This worked on a single Pocket 3 during local 4K HEVC recording. A BLE session was unnecessary. The first release target is 3840 × 2160 at nominal 30 fps in `420v`. Recalling a named shot worked after quitting and relaunching the app. A cold camera restart, optical repeatability and full-length video stability remain unqualified.

Evidence labels below distinguish direct measurements, static observations, derived interpretations and open questions. References to other projects describe their results. Hardware logs contain numeric metadata only. Temporary clips and the trial thumbnail were discarded. No visual inspection, private app execution, source reconstruction, license analysis, USB driver detachment or vendor extension writes were used.

See the [subsequent mic and wireless investigation](mic-and-wireless.md) for the Osmo Client and OsmoCam comparison, input measurements and passive exposure decoding.

## Static inspection

**Observed.** No bundle named Pocket+ was found under `/Applications`. Spotlight located `~/Downloads/Pocket+.app`. The app plist identifies version 2.0.6 (55), bundle ID `affectionstudio.osmocontrol`, minimum macOS 14.0, and executable `Contents/MacOS/Pocket+`. The 8,528,064-byte Mach-O is universal arm64 and x86_64. SHA-256 is `65fd9e2051c18befebce6ccd4747c64ea14e9c3cfa8f27142511eae2f6377172`. Craft Anything 0.6.1 examined all 2,194 arm64 import slots and all 328 arm64 slots of the embedded camera executable. The app contains localized resources and bundled media. Neither is used by this project.

**Derived.** The two arm64 sites supplied in the earlier investigation were independently checked with Craft Anything disassembly. At `0x10021ac38` and `0x10021ad34`, request setup packs 0x21/0x01 with wValue 0x0B00/0x0D00 and lengths 2/8 respectively. These match standard absolute zoom and pan/tilt. Neither the decompiler nor a successful request establishes physical motion. The probes below independently implement the specification.

**Observed / inferred.** Matching APIs, IOUSBHostInterface identifiers and IOUSBInterfaceStruct942 suggest an IOKit plug-in. AVFoundation capture, video/audio data outputs, AVAssetWriter, pixel-buffer adaptors, H.264 and HEVC constants support local recording. Vision rectangle detection and translation registration, CIContext, color/warp kernels and image transforms are linked. Pose storage, pan inversion, directional calibration, zoom history, vertical crop, native portrait confirmation, ActiveTrack conflict and LUT options appear in metadata. Registration could be involved in direction calibration. Its call path and calibration math are unknown. See the [companion static findings](pocket-analysis.md) for per-claim evidence. The arm64 address analysis is specific to this build.

## USB initialization and wire format

**Measured on 2026-12-14.** Apple silicon, macOS 26.6 (25G72), Swift 6.4.2, Pocket 3 in Webcam mode on a dock with another webcam attached. `ioreg` reported `DJIPocket3`, VID:PID `2ca3:0023`, bcdDevice 0x0504, bcdUSB 0x0201, configuration 1. These descriptor versions do not establish the firmware version. Select Webcam on the camera as described in [DJI's webcam instructions](https://repair.dji.com/help/content?customId=en-us03400006962&documentType=artical&lang=en&paperDocType=paper&re=US&spaceId=34).

1. Match a single physical Pocket by VID/PID on IOUSBHostInterface, class 0x0E, subclass 1. Get its interface number, enumerate class-specific descriptors 0x24 and find the camera input terminal (type 0x0201). The VC header reported UVC 1.00, VC interface 0, VideoStreaming interface 1, camera terminal ID 1, processing unit 2 and extension unit 6. `bmControls = 00 2a 00` advertises D9, D11 and D13. The PU bitmap is zero. No standard exposure flags were present.
2. Use IOCreatePlugInInterfaceForService and query IOUSBInterfaceInterface942. Send ControlRequest on pipe zero without a seize, reset, configuration change or USBInterfaceOpen. Apple's [USB device interface guide](https://developer.apple.com/library/archive/documentation/DeviceDrivers/Conceptual/USBBook/USBDeviceInterfaces/USBDevInterfaces.html) and the installed SDK's IOUSBLib.h describe this legacy interface. [CameraController's descriptor traversal][IOUSBConfigurationDescriptorPtr+UVC.swift] separates terminal, processing unit and interface IDs. [UVC-Camera-Control-for-Mac][UVCCameraControl.m] shows USBInterfaceOpen before ControlRequest. Our observed path worked without it while UVCAssistant was attached.
3. For camera-terminal requests, wIndex = (terminal ID << 8) | interface number, here 0x0100. wValue = selector << 8. Class/interface GET uses bmRequestType 0xA1, SET uses 0x21. SET_CUR = 01, GET_CUR = 81, MIN = 82, MAX = 83, RES = 84, INFO = 86, DEF = 87, all hex. INFO takes one byte. Both absolute selectors returned 03 (read/write). Check status **and** returned length. All multibyte payloads below are little endian.

See [USB-IF UVC 1.5 document set](https://www.usb.org/document-library/video-class-v15-document-set), class specification §3.7.2.3 table 3-6, §§4.2.2.1.12–15 tables 4-20 through 4-23, appendix A.9.4 and VS tables 4-76/77. These describe standard semantics. The device's reported revision and actual responses take precedence for capability discovery. [Raw descriptor and request log](evidence/controls.txt).

| Control | Standard encoding | Camera response |
| --- | --- | --- |
| 0x0D pan | signed Int32 at offset 0, arcseconds, positive clockwise from above | −126000…774000, step 3600, default 0. Nominal −35°…215° |
| 0x0D tilt | signed Int32 at offset 4, arcseconds, positive up | −324000…324000, step 3600, default 0. Nominal −90°…90° |
| 0x0B zoom | UInt16 objective focal-length control | 100…400, step 1, default 100. No calibrated optical multiplier |
| 0x0E relative PT | Int8 direction, UInt8 speed for pan, then same for tilt | D12 clear. Not sent |
| 0x0C relative zoom | Int8 direction, digital flag, UInt8 speed | D10 clear. Not sent |

The specification uses 3,600 arcseconds per degree and ±180° bounds for absolute PT. DJI's reported +215° endpoint exceeds that nominal domain. Preserve raw device bounds. We did not drive to the end stops or verify the mechanical zero, sign, coordinate wrap or effective travel. Relative directions encode −1/0/+1 as FF/00/01 (opposite/stop/positive). Arrow nudges compute bounded absolute pairs. D13 roll and vendor controls were left untouched. The CT objective focal-length fields were zero. DJI's [camera specs](https://www.dji.com/osmo-pocket-3/specs) describe camera modes, which cannot establish webcam zoom behavior.

## Position results

**Measured.** The independent C probe saved the live raw pair in memory, changed both axes by one reported step toward zero, sampled at the nominal camera cadence for one second each way, and restored the exact original bytes. Sample times start just before each GET after SET. The first matching sample bounds the observation, not motor latency. Control transfers and scheduling add time.

| Test during UHD recording | Observed result |
| --- | --- |
| [First PT run](evidence/move.txt) | (33480, −315360) → (29880, −311760) → original. First target sample 0.229 s, first return match 0.191 s. An intervening pan sample drifted by 360. 129 frames decoded. |
| [Repeat](evidence/repeat.txt) | Same command and return, target at 0.150 s, return at 0.224 s. 129 frames decoded. |
| [Zoom +1](evidence/zoom.txt) and [zoom +10](evidence/tenth.txt) | 100 → request 101 → observed 100. Request 110 → observed 109 → restore 100. Successful SET alone does not confirm the requested zoom. |
| [App library tests](evidence/production.txt) | A new USB handle reopened a serial-bound position and real JPEG. A move reached within 360 raw pan units of the requested value. Restore yielded 120240 against 119880 saved. Separate runs exercised graded capture and the Pocket microphone. |
| [Automatic restore](evidence/automatic.txt) | An isolated shot store enabled auto recall. A new Rig opened its own USB session and restored pan 120600 from an offset of 116640. Independent GET returned 120960, a difference of 0.1°. No cable was removed. |
| [Native app](evidence/app.txt) and [restart](evidence/recall.txt) | Saved 120240, −360, zoom 100. Quit and reopened. During recording a left step read 116280, −360. Clicking the persisted shot read 120600, −360. 258 frames decoded in 8.643333 s, no nonincreasing timestamps, max file gap 66.667 ms. The UI reported a near match. |

**Inference.** Intermediate readbacks and idle drift are consistent with live position feedback. They do not prove an absolute encoder or optical alignment. One observed quantum was 360 (0.1°), finer than GET_RES. Saving the unrounded feedback avoids discarding that information. The observed head posture changed between test groups. No inference about its cause was made. Never replay a position from a different camera or assume a remounted base kept the same reference.

## Video path and constraints

[AVFoundation enumeration](evidence/formats.txt) reported both `420v` (8-bit bi-planar video-range 4:2:0) and `2vuy` (packed 8-bit 4:2:2). Sizes were 720×1280 and 1280×720 at 25/30, 1080×1920 and 1920×1080 at 24/25/30, and 3840×2160 at 24/25/30. Only UHD 2vuy also listed 48/50/60. These are rounded labels. A portrait-shaped buffer does not establish native portrait framing. See [OpenPocketCine webcam measurements][webcam.md] for a separate macOS host's comparable format list and unsuccessful 2vuy trials.

**Measured.** Releasing the configuration lock before start returned 1080×1920 on an early 4K request. Holding it during capture yielded the requested 3840×2160. The app restores the previous format and frame durations during reconfiguration. macOS does not provide the iOS `.inputPriority` preset. The probe received no recommended HEVC settings before start, so both writers specify dimensions and HEVC explicitly. [DiscoverySession](https://developer.apple.com/documentation/avfoundation/avcapturedevice/discoverysession), [activeFormat](https://developer.apple.com/documentation/avfoundation/avcapturedevice/activeformat), [lockForConfiguration](https://developer.apple.com/documentation/avfoundation/avcapturedevice/lockforconfiguration%28%29), [video output](https://developer.apple.com/documentation/avfoundation/avcapturevideodataoutput), [writer](https://developer.apple.com/documentation/avfoundation/avassetwriter), [TN2445 on dropped frames](https://developer.apple.com/library/archive/technotes/tn2445/_index.html) and [Osmotic's webcam service][WebcamService.swift] inform this path.

- [UHD 60 test](evidence/uyvy.txt) selected 2vuy and verified active format with a 0.0166666 s interval. No frame arrived in the 20 s window taken from OpenPocketCine's tests. This configuration is excluded from the app. Other firmware, 48/50 and alternative transport paths are unknown.
- [Recovery and stream commit](evidence/long.txt) identified USB format 1 MJPEG and format 2 frame-based H264. A read-only 26-byte VS COMMIT GET_CUR (selector 2, interface 1, no entity) during 420v capture selected format 1, frame 5, interval 333333 × 100 ns, about 30.00003 fps. No explicit VS writes. The wire encoding, host pixel layout and saved codec are separate.
- That run decoded 670 HEVC frames over 22.63 s (29.61 fps, 28.26 Mb/s average). Repeated PTZ reads succeeded. No delegate drops or writer backpressure were reported, yet the largest input PTS interval was 259.3 ms. Early short clips exceeded 30 fps on average. Arrival timestamps are variable and startup gaps matter. A first FFmpeg null-output conversion warned about duplicate timestamps under rescaling. Direct packet DTS and decoded PTS checks and a demux-time-base decode resolved the distinction. [Verification script](../Diagnostics/verify.sh).
- The diagnostic MOV reported SMPTE 170M primaries/matrix and BT.709 transfer. The ungraded GUI file reported unknown tags. The processed branch explicitly renders to Rec.709. No claim of D-Log M, HDR, native 10-bit, calibrated color, losslessness, in-camera quality or sustained throughput follows from dimensions or metadata. Color charts and microphone sync checks remain necessary.

## Follow-up on sensor and sound

See [camera readings and Mic 2 experiments](pocket3-controls.md). Initial decoded-sample checks found digital silence on both channels. The owner found camera mute enabled. After unmuting, decoded HEVC and ProRes movies had audio on both channels. Two undocumented extension selectors responded to read-only UVC requests. Their purpose is unknown.

## Processing, telemetry and virtual camera

**Implemented design.** Metal-backed Core Image and a latest-frame MTKView implement preview. Preview transforms are separate from movie orientation. A stitchable radial warp uses a user-adjusted cubic coefficient, without model-specific calibration. Unit-domain RGB .cube files feed [Core Image color cubes](https://developer.apple.com/documentation/coreimage/cifilter-swift.class/colorcube%28%29). Vision's [face rectangle request](https://developer.apple.com/documentation/vision/vndetectfacerectanglesrequest) runs only when enabled. The largest face drives one bounded correction toward the central third. Physical direction can be inverted manually. The app detects rectangles without identifying people. Tracking pauses on unexpected motion. It cannot query or disable ActiveTrack. [Preview rotation API](https://developer.apple.com/documentation/avfoundation/avcaptureconnection/videorotationangle) is an alternative to the app's post-capture transform.

**BLE hypothesis.** The app's plist associates Bluetooth with battery and camera recording status. FFF0, FFF4, FFF5 identifiers, CoreBluetooth discovery and notification/write selectors are present. The user-supplied prior analysis also describes FFF4 notifications, FFF5 writes and DUML CRCs. We did not verify that pairing sequence on hardware. [Osmotic BLE][BluetoothService.swift] and [Kaze's Pocket 3 notes][POCKET3_DUML_PROTOCOL.md] describe subscribing on both channels and an additional pairing write. OpenPocket uses [CBCentralManager](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager) only on request, connects to a selected advertiser and subscribes. It sends no proprietary pairing or recording command. A camera may remain silent.

**Public protocol evidence.** [OpenPocketCine DUML framing][duml-frame.md] and [Osmotic's frame definitions][DjiMessage.swift] describe 0x55, a 10-bit length, version, header CRC8 (reflected 8C, seed 77), endpoints, sequence, flags, set/command, payload and LE CRC16 (reflected 8408, seed 3692). Kaze describes 0D/02 payload byte 20 as percent and 02/80 byte 0 as idle 01, recording 81 or transition 41/C1. Its 04/05 telemetry uses signed tenths of degrees for pitch, roll and wrapped yaw. This is a different coordinate system from USB. Our decoder tests use independently calculated synthetic frames. [OpenPocketCine wireless transport][duml-transport.md] describes a camera SoftAP session with TCP 7001 and UDP 9004, and [gimbal notes][gimbal-controls.md] describe native commands with posture constraints. These are research leads, not a basis for sending untested SD or motion commands. No wireless client, SD writes or camera-side pairing was attempted.

**Virtual camera.** The installed reference includes `Contents/Library/SystemExtensions/affectionstudio.osmocontrol.camera.systemextension/Contents/MacOS/PocketCamera`. Its plist declares CMIOExtension and a Mach service. The host imports CMIOStreamCopyBufferQueue and stream start/stop functions. Sink properties and sample buffer symbols in the extension suggest a host-to-sink-to-source relay. Exact scheduling is unknown. The independent experimental provider is separate from the normal app. See [Apple camera extension guide](https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o), [WWDC22](https://developer.apple.com/videos/play/wwdc2022/10022/), [CMIOExtensionStream](https://developer.apple.com/documentation/coremediaio/cmioextensionstream) and [system extension entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.system-extension.install). No provisioning profiles were available for activation. The [OBS sink test](../CameraExtension/README.md) subsequently verified synthetic output on macOS. Conferencing apps and the provisioned OpenPocket extension remain unverified.

## Follow-up production tests

**Observed in reference metadata.** Craft Anything found open-palm and two-finger names, clipping and tracking warnings, scene transition timing and blur terms. These establish useful interaction ideas. They do not determine the action mapping, recognition algorithm, transition curve or a working codec. No reference implementation or artwork is included.

**Independent hardware evidence.** The [test summary](evidence/production-controls.txt) records a 3600 arcsecond pan step and exact return during a Mac UHD HEVC take with pause and resume. The packaged app recorded via the [MCP helper](automation.md) while a separate instance of the production Rig in the hardware test issued the moves. This validates coexistence and reported feedback. Image alignment, motor timing, MCP keyframe dispatch and overnight reproducibility still need separate checks. Frame → Recall uses the same eased motion engine for positive durations. There is no simulated image transition.

**Recording.** The independent [ProRes 422](https://developer.apple.com/documentation/avfoundation/avvideocodectype/prores422) test wrote 160,929,629 bytes in 2.267 seconds, about 71 MB/s including audio and container overhead. Its 200 ms longest frame interval warrants a longer test before production. HEVC remains the default. The 22.20-second HEVC growth test decoded 669 frames. Repeated reads of fileSizeKey on a reused URL previously gave a stale length. Reading file attributes and refreshing volume metadata fixed this test. The estimate divides available bytes by measured growth per active second. The writer uses the ten-second [movie fragment interval](https://developer.apple.com/documentation/avfoundation/avassetwriter/moviefragmentinterval) recommended as a minimum for external storage. The UHD 60 retry selected the requested 2vuy format and duration but received no frames in the diagnostic window. The cause remains unknown.

**Vision.** A [hand pose request](https://developer.apple.com/documentation/vision/detecting-hand-poses-with-vision) compares fingertip and middle-joint distances from the wrist in image coordinates. Index and middle extended request local start. Four extended fingers request local stop. The opt-in gate requires one whole recording clock tick of evidence, subtracts missed time and suppresses repeat firing. The live probe detected a face and an open hand without completing either hold. Subsequent changes to tolerate missed observations have only automated coverage. This evidence does not establish gesture reliability, lens focus or tracking accuracy.

**Bluetooth.** On the selected Pocket, OpenPocket received a battery reading of 81% in the UI and MCP. No live camera recording or card status was observed. The extended 02/80 video status parser uses [Kaze's field survey][POCKET3_DUML_PROTOCOL.md] for total/free MiB, seconds and mode with synthetic tests. The documented SD control path in a [direct DJI session](https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/handbook/src/content/docs/devices/pocket-3/connection.md) does not establish an equivalent write on this Bluetooth subscription. No SD or wireless command was sent.

## Craft Anything evidence index

The identifiers refer to the local MCP sessions. The hardware captures linked above and public references remain useful outside those sessions. Import coverage is arm64 only. Metadata hits do not establish reachable behavior.

| Record | Evidence |
| --- | --- |
| Gesture and tracking metadata | `ev_04303a8e490cb2cb0fe8550345e7038a35ed31bf2dd785ef62051dac234592cc` |
| Two-finger and scene metadata | `ev_dc92a47024325cee69a344a027c0884f0c65dd536cc712aa4092af7ba316bd82` |
| Independent production test summary | `ev_adb6f51425a0caaab08259b47fea13741d7c5a7052b40d49380ff8b176a422f2` |
| Bundle plist | `ev_3905667dc4857d6b0b61a9553efdd7919ffcf0e45ccdbf45358daa9398f3fbb9` |
| Host arm64 imports | `ev_672852416b31d640518edab9adf2c7fcee70b6464c07de11b591c4ffb353a875` |
| Pose and LUT strings | `ev_be51b459029b0f10277e02e1bcf8e93028a35088f1e4b7b132b3b032710b5b56` |
| USB and BLE strings | `ev_1aa02c7633bd9d441a70c8a7f8b42086325acf7030502a3d5cbd685b22f4d3de` |
| Orientation and framing strings (partial) | `ev_60588a879059d611c160daef5b67fb9f88a1b5de1d10d7db9de33687761b8d33` |
| Camera extension plist | `ev_06bd883f7c4837efa6452b72a4534c4beaab98d4081fab508ee2f2c5d54ccf57` |
| Extension arm64 imports | `ev_4f55ff7385d7e99042e9bbe1527429a9b26ae917bc1e7378676f83dc0267361a` |
| Zoom request | `ev_60fff8965c9c8b5feebb38d149c0c1521d6ef39bfcbf65afbe0fc1cf954148a5` |
| PT request | `ev_1fb34cc59920a7422e9a579d206bf42378b3a1c4b72f53dd6c09a9bae2cd8fed` |
| USB descriptors and GET | `ev_50883054b3bf72c369919c908840f8c1ecd453928fbd0d8975c8d7c0d34658ce` |
| AVFoundation enumeration | `ev_0bccf0b357247626dfc7c732a4e297c59cc814a37f84e73bd59513ddd4c66458` |
| PT trial | `ev_dfb618f11c4021eac543054d7463307de16ae6c0cb93da1fc18b211af2971cff` |
| Repeated PT trial | `ev_3da8a2e0e27de2fa51b7cf25b2f95b91e24fc16bad0ec8544a588fba9a45981b` |
| Zoom +1 | `ev_119f73db905d315d8d56329cbc4ca3e6c1424848ae123706e9ced4d4bd78f73c` |
| Zoom +10 | `ev_12dad3286a355fbb7ec7fc58d3241401c401c52d953d8f1b1b0ab95d5a3fd334` |
| UHD 60 | `ev_5342540f90535e20fa20516f98d636dae0806c733f052e3b715a00f28acb61c9` |
| Transport and UHD 30 | `ev_88cf2c934a29c1c75b0d61b7ce683e318557868b9d922480eb1796e98db703c0` |
| Application code tests | `ev_b16ff59dcbae64490b99bef62aac03bd536672329d0a3119df23f09264f881e1` |
| Native recording | `ev_3feb6750b69002e0f0a5807d2c4cf3abb568eb39a58cd03369da9229acc8de1a` |
| Automatic restore | `ev_109ad3091534af9111e27a2ba4c1cfba3173943d32abb3b2bd858824be6b5c3c` |
| Native relaunch and recall | `ev_41f691566a0947de6b35e70ac0730d0cf65cd79da8f23a0f3a561367ef24e94b` |

[webcam.md]: https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/handbook/src/content/docs/devices/pocket-3/webcam.md
[gimbal-controls.md]: https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/docs/gimbal-controls.md
[duml-transport.md]: https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/handbook/src/content/docs/protocol/duml-transport.md
[duml-frame.md]: https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/handbook/src/content/docs/protocol/duml-frame.md
[WebcamService.swift]: https://github.com/smithplus/Osmotic/blob/e5c1498eb8986f4d8c0f38c3bda3c8583e90eb16/Sources/Osmotic/Services/WebcamService.swift
[BluetoothService.swift]: https://github.com/smithplus/Osmotic/blob/e5c1498eb8986f4d8c0f38c3bda3c8583e90eb16/Sources/Osmotic/Services/BluetoothService.swift
[DjiMessage.swift]: https://github.com/smithplus/Osmotic/blob/e5c1498eb8986f4d8c0f38c3bda3c8583e90eb16/Sources/OsmoticCore/DUML/DjiMessage.swift
[POCKET3_DUML_PROTOCOL.md]: https://github.com/brianmerchant/Kaze-for-DJI/blob/341a35de18493ff61f97c93b8b10161a7512aa36/docs/POCKET3_DUML_PROTOCOL.md
[UVCDevice.swift]: https://github.com/itaybre/CameraController/blob/5cc4a67cf7be2442937bf43f89d5d317039faf2c/UVC/Models/UVCDevice.swift
[IOUSBConfigurationDescriptorPtr+UVC.swift]: https://github.com/itaybre/CameraController/blob/5cc4a67cf7be2442937bf43f89d5d317039faf2c/UVC/Extensions/IOUSBConfigurationDescriptorPtr+UVC.swift
[UVCCameraControl.m]: https://github.com/lukas2511/UVC-Camera-Control-for-Mac/blob/9e711b0de8cabeea1b8922213dc271d9d4acfa26/UVCCameraControl.m
