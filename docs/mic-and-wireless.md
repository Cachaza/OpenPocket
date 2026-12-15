# Microphone routing and wireless investigation

## What the camera sent

A single Mic 2 was paired to this Pocket 3 in Webcam mode. The owner turned the transmitter off and back on, leaving camera mute off and the USB cable attached. The [Core Audio probe](../Diagnostics/audio.swift) measured the same stereo input throughout. It compared each Float32 left/right pair without retaining audio.

| Owner-reported state | Pairs measured at 48 kHz | Unequal pairs |
| --- | ---: | ---: |
| Mic 2 on | 96,256 | 0 |
| Transmitter off | 96,256 | 95,845 |
| Mic 2 reconnected | 96,256 | 0 |

**Observed.** All three windows contained signal. [AudioObjectHasProperty](https://developer.apple.com/documentation/coreaudio/audioobjecthasproperty%28_%3A_%3A%29) reported no input mute, volume scalar or data source property on the main element or either channel. [Numeric record](evidence/mic-switch.txt).

**Inferred.** This setup duplicates one wireless transmitter to both channels and sends differing stereo from the camera array. OpenPocket compares the actual samples before local gain. It requires two seconds of consistent non-silent buffers, matching the diagnostic interval. A buffer with unequal channel data indicates stereo. A silent buffer clears the estimate immediately. The UI distinguishes listening, likely Mic 2, likely camera mics, no signal and unknown format.

**Unknown.** A mono camera setting, two transmitters, another firmware version, noise reduction or a different channel layout can defeat this inference. No signal cannot identify a mute switch. The camera's own wireless microphone settings remain authoritative. See [DJI's Pocket 3 manual](https://dl.djicdn.com/downloads/DJI_Osmo_Pocket_3/UM/20250826/DJI_Osmo_Pocket_3_User_Manual_v1.0_en.pdf#page=31).

## Two different switches

- **Direct pairing.** The Pocket decides which microphone feeds USB. OpenPocket keeps that route and changes the estimate next to the live meter. This works without an additional receiver. Powering the transmitter off can leave the camera microphones live.
- **Mac receiver.** [AVCaptureDevice notifications](https://developer.apple.com/documentation/avfoundation/avcapturedevice/wasconnectednotification) trigger rediscovery. With auto-switch enabled and an audio route selected, a single recognized DJI Mic receiver takes priority. A manual selection wins while that receiver stays attached. The stored preferred input survives the override. Removing the receiver restores the preferred input, falling back to the Pocket if available. Missing input and changes are visible. Video only stays video only. Generic USB inputs require manual selection. Receiver matching uses the advertised name and has only synthetic coverage.
- **During a take.** Manual route changes are locked. Automatic changes wait until completion. If a mic disappears, the app warns and keeps the writer intact where AVFoundation permits. Missing sound cannot be recovered. A capture-session runtime failure can still finish a take early.
- **Local mix.** Mute and the linear level from zero to unity apply to the Mac movie and [audio preview volume](https://developer.apple.com/documentation/avfoundation/avcaptureaudiopreviewoutput/volume). Metering and source detection precede gain. Unity passes through the original sample. Other levels scale private PCM copies with the original presentation timestamps. The controls reset on launch. They never write the transmitter, camera or macOS defaults.

## Reference evidence

The subject was the already open Pocket+ 2.0.6 executable under Downloads. Only static metadata and API references were inspected. No reference code was executed or incorporated. The vendor describes [receiver recovery and direct-pairing estimates](https://pocketplus.app/features/auto-mic-switch/), [scene shortcuts](https://pocketplus.app/features/scenes/) and [one-time framing](https://pocketplus.app/features/auto-framing/). OpenPocket uses its own UI, capture code and recognition rules. Its group framing keeps the existing zoom.

| Craft Anything evidence | Observation or boundary |
| --- | --- |
| `ev_002b849e54daed1b8d6aa7e7fb2a2e5b93bf7a1d806e7de7524793c415dd1309` | Input menu, device list, selected source ID, fallback and return messages |
| `ev_21f7545dd074f974561f1739351482b592f26f2a7015ba82e04c91de753271b1` | Temporary automatic switch state and separate BLE identity |
| `ev_abd835ff1013eb5d7b29accfe3b6ff8694336028cd3ea455243360561a2b1662` | DJI audio classification and mono/stereo probe fields. Their exact algorithm and limits are unknown. |
| `ev_5d6bf9e46027548ae65ed5dfba6b29a433236edea8285a2483a53802c9d1579b` | Battery, scene duration and audio probe fields. This string search did not establish a Wi-Fi control path or a radio microphone command. |
| `ev_02f10a0ff42b4c9400bc7f33511b4c01b1184cec3285e69d67aceeab058aa19f` | Independent operator-assisted recording input measurements above |

## What a wireless session could add

The two MIT projects below were inspected at pinned commits. No code or dependencies were imported. These are upstream reports, separate from OpenPocket hardware tests.

| Project | Evidence relevant to Pocket 3 |
| --- | --- |
| [Osmo Client](https://github.com/luisreysan/osmo-client/tree/96cff353fb2ea582ed2e9835b183a82aeecf430b) | Reports real Pocket 3 live view, gimbal, zoom, formats, gallery and multiview. Direct camera Wi-Fi is needed for Pocket 3 thumbnails and downloads in its tests. The client also documents record control, exposure, white balance and mode-specific capabilities. Support varies by model. |
| [OsmoCam](https://github.com/luisreysan/osmocam/tree/2b1b8a1f94f59578f5092d562fa937fafd0d3a74) | Reports Pocket 3 wireless preview at H.264 1280 × 720. Its [protocol notes](https://github.com/luisreysan/osmocam/blob/2b1b8a1f94f59578f5092d562fa937fafd0d3a74/docs/PROTOCOL.md) describe a TCP 7001 session introduction, UDP 9004 link and fragmented video. The Pocket 3 sends its initial keyframe at stream start. This is a separate stream from a 4K camera recording. |

[Osmo Client protocol §§7.1, 7.4 and 8.3](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md) describes named status messages, including BLE delivery under some conditions. OpenPocket now passively decodes CRC-validated 00/99 messages with the documented cam_expo_param layout. It reads a little-endian ISO at data offset 16 and shutter at offset 20. Shutter bit 15 selects reciprocal seconds. The last received BLE exposure is kept separate from USB frame metadata and cleared on disconnect. Synthetic tests cover a complete message, truncation, topic mismatch and both shutter encodings. A live Pocket 3 push is unverified. No subscription, pairing or setting command is sent by this parser.

A [subsequent Wi-Fi test](camera-tracking.md) verified native tracking alongside USB Webcam capture. [Camera audio tests](pocket3-controls.md#wireless-microphone-and-channel-controls) then confirmed a separate camera mute flag, wireless gain and channel selection. Use these reports for mute and gain. The USB channel comparison above remains an estimate of the active source. Transmitter identity and two-transmitter routing remain unverified. [Standalone SD recording](standalone.md) produced 48 kHz AAC.
