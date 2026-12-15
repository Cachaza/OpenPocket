# Recording from the desk

**Record** opens first. Aim moves the camera, Track sends a rectangle to the Pocket, and Focus sends an image point. Check the image after a focus request. The Pocket can acknowledge without reporting whether the subject became sharp. The exposure and microphone summaries open the corresponding controls. A Wi-Fi preview is a framing aid. Verify quality against the SD original.

**Adjust** controls what you see on this Mac. The histogram counts pixels by brightness in each RGB channel. Dark values are on the left and bright values on the right. A pile-up against an edge can mean clipped shadows or highlights. Check the clipping overlay and the image before changing exposure. A deliberately dark scene need not have a centred graph.

For automatic D-Log M monitoring, obtain a compatible conversion cube from [DJI](https://www.dji.com/downloads/softwares/osmo-pocket-3-dlog-to-rec709). In Adjust choose **Auto D-Log M** and import the conversion. Do not select the same cube a second time as a creative look. The app enables the conversion before creative adjustments when the Pocket reports D-Log M. It ships without DJI’s LUT. The SD original remains in the selected camera profile. A synthetic inverse cube test verifies profile gating, original comparison and double-application prevention. Preview conversion fidelity needs comparison against an editor using the same cube.

**Automate** stores [wireless presets](wireless-scenes.md) and exposes [local MCP](automation.md). The app cannot guarantee physical repeatability if the mount moves or the gimbal reference changes.

## Independent wireless observations

* On the tested Pocket 3 in 4K30, the 47-byte lens report contained little-endian 16-bit minimum, maximum and current readings at offsets 10, 12 and 14. Values 217 and 434 represented 1× and 2×. A camera zoom request (02/B8) produced a 217 → 239 → 217 round trip. Bounds come from the report. Other resolutions need validation.
* A centred 02/30 focus point received a success reply. This does not establish optical focus or continuous AF. Separate exposure metering writes are intentionally omitted.
* In the observed 114-byte audio status, big-endian readings at offsets 2 and 6 changed and the scale fields at 10 and 12 reported 100. During a separate idle mute round trip the median first indicator went 51 → 10 → 51 (17 polls per condition). This is experimental indicator telemetry. There are no decoded headphone samples, confirmed channel semantics or dB calibration for the Wi-Fi path. Use USB or check a short SD original for sound.
* The latest-file listing on short clips contained a 32-bit byte count. In a 326-byte manifest for a long take that field was zero. Byte 182 was 0x14, followed by little-endian 64-bit size 7,630,883,639 and 0x17,0,0x18. An independent HTTP byte-range query returned the same full length. The importer requires a single matching extension layout when the short count is zero. It checks the full size against HTTP before checking disk space. It checks the transfer length and opens the video track before moving the copy into Imports. This is not a checksum. The importer copies only the newest entry and leaves the card untouched.

Compare [Osmo Client’s protocol notes](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L808-L812), [OpenCine camera requests](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/Commands.swift#L305-L310) and [audio status](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/CamAudioStatus.swift). These are interoperability leads. Packet layouts can vary across DJI models and firmware.

## Attended recording test

After checking storage and sound, selecting a target and confirming the box visually, use `python3 Diagnostics/TakeCheck.py 20` for a real twenty-minute recording. Keep the camera in sight. The test stops tracking, requests import and checks the resulting file size. If communication fails, verify the recorder on the Pocket immediately. Review the file and card segments before deleting anything. Never commit private test media.

## Sustained test on a Pocket 3

The attended test used normal Video at 4K30 with Normal colour and the Pocket’s ActiveTrack. The Mac requested a stop at 20 minutes. Across 1,170 samples the camera reported lock in all 1,170, pan spanned 3.1° to 49.4°, tilt spanned −14.9° to −0.6° and the preview advanced between every pair of samples. The decoder counter increased by 35,952. This does not prove that the correct subject stayed in the box throughout or that the preview dropped no frames. One sample at reported second 354 showed mute. The camera confirmed idle and the tracking stop.

This run started with the previous recorder and used an external diagnostic to coordinate the stop and import. The first transfer was refused because the short size was zero. We retried import from the updated app after examining the independent size response. This is a separate test from in-app automatic import on stop. No private media or camera identifiers are included here.

The resulting file was a single 7,630,883,639-byte MP4. It contains 35,960 frames of 3840 × 2160 HEVC Main 10 at 30000/1001 fps (1,199.865 s) and stereo AAC at 48 kHz (1,199.787 s). FFmpeg decoded the entire video and audio with exit status zero under `-xerror`. It warned about time scale and frame-rate estimation while probing the multi-stream container. Ten consecutive 100 ms bins starting at 353.9 s decoded to exact zero on both channels. The camera mute status agreed. The trigger for the mute is unknown. The app now retains the first observed mute time in Record and MCP through the end of the take, until another take starts or the link closes. A missing warning cannot guarantee good sound.

A separate short take exercised in-app automatic import without a manual import request. The app showed transfer progress and copied 17,581,573 bytes. The local HEVC and AAC streams decoded successfully. This confirms automatic transfer on the shorter test only. Longer recordings can still split on the camera. Review every part before removing media.

A separate intentional mute at camera second 1 on an idle-then-record test confirmed that the alert persisted in the Record workspace and `get_diagnostics` after unmuting and stopping. This test does not identify what caused the earlier mute.
