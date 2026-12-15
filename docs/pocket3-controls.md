# Pocket 3 controls and Mic 2 investigation

Test date 2026-12-14. See the [numeric evidence](evidence/controls-audio.txt), [baseline transport investigation](interoperability.md) and [release feature matrix](features.md). All conclusions about the device apply to this camera, firmware and Mac in Webcam mode.

## Direct pairing and audio

**Observed.** The owner reports direct transmitter pairing. The camera volume bar was not visible during the check. macOS listed one DJI input, OsmoPocket3 (model OsmoPocket3:2CA3:0023), stereo at 48 kHz. The generically named USB Microphone used vendor 046D. It was excluded. There was no separate DJI receiver input. Pairing status and a transmitter name are not encoded in these PCM samples.

**Initial muted test.** The stereo track in earlier tests established muxing only. This time the app decoded both AAC channels to Float32 PCM using AVAssetReader. Every sample in the HEVC and H.264 recording trials was exactly zero. The test deliberately fails if both channels are silent. No arbitrary speech threshold or noise gate is used. FFmpeg also measured negative infinity dBFS on both channels. A third check used the audio device UID and a Core Audio HAL callback, bypassing AVFoundation, and saw zero on both channels. The same movie writer with two distinct test tones produced two distinct nonzero decoded peaks after a pause. This isolates a real input problem upstream of movie encoding. It does not identify the cause. No test recording or thumbnail is retained.

**Resolved signal failure.** The owner found mute enabled on the Osmo itself. After unmuting, the [independent probe and two decoded movies](evidence/production-controls.txt) contained nonzero audio on both channels. The HEVC clip peaked at −36.24 dBFS per channel. This establishes camera USB audio in Webcam mode with the transmitter reportedly paired. Identical peaks cannot distinguish the transmitter from the internal mics or prove independent stereo content. Compare transmitter mute on and off while leaving camera mute off to isolate the source. These trials controlled only local recording.

[DJI's Pocket 3 FAQ](https://www.dji.com/osmo-pocket-3/faq) describes the wireless microphone link and the volume bar. [DJI's Mic 2 guide](https://support.dji.com/help/content?customId=en-us03400009881&lang=en&re=GB&spaceId=34) distinguishes a powered receiver connected by USB for computer audio from the transmitter's USB file access. A transmitter cable alone does not establish a second Mac audio source. Check the [hardware sequence](checklist.md) before relying on direct pairing.

The [follow-up investigation](mic-and-wireless.md) tested the transmitter on, off and back on. The latest build supports automatic receiver selection and fallback. With auto-switch off, the app selects only the chosen input. The Pocket route follows the camera across USB port changes. With automatic fallback disabled, a lost input blocks new takes until the user reconnects or selects another route. A zero input buffer shows a warning and requires confirmation to start. A take with no nonzero samples has a separate warning on completion. Meter values are per-buffer absolute peaks converted using 20 log10 of amplitude. No signal is distinct from missing samples. Monitoring defaults off. Presence of audio cannot distinguish a transmitter from the camera's internal microphones.

The Mac [audio output](https://developer.apple.com/documentation/avfoundation/avcaptureaudiodataoutput) delivers Float32 PCM for the meter. Request recommended encoder settings **before** setting the PCM format. Querying afterward on this host mixed linear PCM keys into AAC settings and AVAssetWriterInput raised an exception. The corrected order was exercised with both codecs.

## Sensor, gimbal and preview

**Verified.** The camera terminal advertises absolute PT and zoom. The processing unit bitmap is empty. The [AVFoundation focus](https://developer.apple.com/documentation/avfoundation/avcapturedevice/isfocuspointofinterestsupported), [exposure](https://developer.apple.com/documentation/avfoundation/capture-device-exposure) and white balance queries all returned false for the modes tested. The macOS SDK marks direct ISO, exposure duration, lens position and white balance gain APIs unavailable on Mac. Frame properties were empty. The reader accepts explicit EXIF exposure time, ISO, F-number and WB mode only. No value is inferred from frame rate or grading.

One position read returned tilt −339480 arcseconds (−94.3°) despite a declared lower bound of −324000. A strict read correctly rejected it, which previously disconnected PTZ. The UI now polls raw feedback, rejects saving or automatic recall outside the writable range and allows a zoom-only transaction. Strict target validation still applies to every PT write. Recovery at this particular out-of-range position needs retesting.

**Measured, meaning unknown.** [UVC §§3.7.2.7 and 4.2.2.5](https://www.usb.org/document-library/video-class-v15-document-set) describe extension descriptors and request layout. Unit 6 advertises two selectors. GET_INFO returned 3 on both, GET_LEN returned 16 each. GET_CUR returned eight nonzero bytes for selector 1 and zero for selector 2. Neither block started with 0x55. The diagnostic records only counts. No vendor SET was sent. No mapping to camera settings is established.

**Public evidence from another transport.** [Kaze's direct-session protocol](https://github.com/brianmerchant/Kaze-for-DJI/blob/341a35de18493ff61f97c93b8b10161a7512aa36/docs/CAMERA_SETTINGS_PROTOCOL.md) associates the named-property bus with exposure, image effects and lens state. [OpenPocketCine's camera settings](https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/handbook/src/content/docs/devices/pocket-3/settings.md) documents mode-specific settings and focus sequencing. Those observations are from DJI sessions. They do not prove that the same messages work over USB extension controls or passive BLE while streaming. The [DJI manual, Webcam section](https://dl.djicdn.com/downloads/DJI_Osmo_Pocket_3/UM/20231110/DJI_Osmo_Pocket_3_User_Manual_v1.0_en.pdf#page=26) describes swiping left from the camera's right edge to access exposure, white balance and focus.

Clicking the image crops the monitor at native pixel scale or at least double its fitted scale. This aids sharpness inspection and never changes lens focus or saved framing. The renderer works after preview orientation, excluding the letterbox. The [Core Image temperature filter](https://developer.apple.com/documentation/coreimage/citemperatureandtint) uses its 6500 K neutral. The software adjustment range follows the 2000–10000 K endpoints reported by OpenPocketCine. Other image slider ranges come from Core Image filter metadata. Style strength is the fraction of processed color in a dissolve. The RGB histogram uses a bin for each 8-bit channel value and Core Image's default display height.

## Craft Anything observations

Static metadata only, Pocket+ 2.0.6 (55), same local target as the [bundle notes](pocket-analysis.md). Compared with the [public feature list](https://pocketplus.app/free-vs-pro/). No decompiled code, art or licensed looks were incorporated.

| Evidence | Observation | Boundary |
| --- | --- | --- |
| `ev_3aaf9cdb25004005985b6022b36cc0ec77499bfa39893f215439ddcd4c7d8ed8` | Joystick vector, velocity and pending PT state | The exact curve and timing remain unknown. OpenPocket uses its own continuous AppKit thumb and a quadratic response. A one-point outline defines the drift allowance. The track radius is twice the thumb radius. |
| `ev_219a14a39a986c3ff6fadc5d9c672d72e1ab5c2173c073868f6b466d230c3577` | Audio channels, meter and mono/stereo probing | No proof the app identifies a directly paired transmitter from USB audio. |
| `ev_a7e9100a4639925854cda0b117c89accf053b552bccad0e07b9b7bb31ed2534e` | Core Image adjustment names, LUT intensity and clipping state | No evidence here of a sensor write. |
| `ev_e5fbab1a5f9a591f29d9e029aba6fcc384a7ee6204d1d6dea0a07fed6cd26aa3` | Local numeric diagnostic record | Independent of the commercial app. |

## Camera settings over Wi-Fi while USB is live

**Hardware observations, 2026-12-15.** A separate diagnostic first queried the selected Pocket 3 while OpenPocket received 3840 × 2160 over USB. All values below are hexadecimal wire bytes unless units are shown. The packaged app then repeated the camera controls via local MCP. Changes were verified by reading the camera back. No SD recording command was sent.

| Operation | Reply or observation | Interpretation |
| --- | --- | --- |
| Exposure mode `02/1F`, ISO `02/2B`, shutter `02/29` | `00 01 00`, `00 00`, `DF` | Automatic exposure. The direct queries did not yield current ISO and shutter. |
| White balance `02/2D` | Initially `00 00 14 00 00 00` | Auto with a saved manual value of 2000 K. This says nothing about the temperature currently selected by Auto. |
| White balance `02/2C` | Sent `06 15 00 00 00`, received `00`, then read `00 06 15 00 00 00` | The camera switched to manual 2100 K. |
| Restore white balance | Sending Auto with temperature byte `14` returned to Auto but retained `15`. Selecting manual 2000 K then Auto restored the entire original reply. | Returning to Auto preserves the last manual setting. |
| Exposure report `00/99` | Receiver `28` accepted a subscription for `cam_expo_param`. Its 44-byte data field included `32 0F 00 00 1E 80` at offset 16. | ISO 3890 and 1/30 s. The stream continued on reconnect. Both capability subscriptions for WB and exposure mode returned `01`. |
| Auto exposure compensation `02/2E` | `11` and then `10` each returned `00`. Topic offset 6 went from `10` to `11` and back to `10`. | 0 EV → +⅓ EV → 0 EV. Separate acceptance and readback. |
| Packaged app | SwiftUI showed ISO 4030 and 1/30 s. The app confirmed the EV round trip and manual 2000 K → Auto. | The camera reported the same initial settings after testing. No precision or image-quality calibration is implied. |

**Implementation.** [Osmo Client’s topic subscription](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L261-L280), [exposure commands](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L395-L415), [white balance](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L499-L503) and [topic layouts](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L596-L613) informed the independent Swift implementation. OpenPocket offers 2000–10000 K in 100 K steps and −3…+3 EV in thirds. These are reference ranges. Only the values above were tested on this Pocket. A new session sometimes produced `E1` or missing settings before a successful refresh. The app rechecks missing settings after the initial command window. It never automatically repeats a write. Use Refresh after a touchscreen change. Check the Pocket itself if a response is missing.

**Limits.** ISO and shutter are last-reported values. Manual ISO and shutter were tested separately below. Aperture, lens focus, color profile writes and SD recording remain unverified in Webcam mode. See [standalone results](standalone.md) for native colour and SD recording. [DJI’s FAQ](https://www.dji.com/osmo-pocket-3/faq) documents manual ISO and shutter in Pro mode and Mimo. This does not establish those commands in Webcam mode. Software contrast, saturation, LUTs, temperature correction and exposure correction remain independent.

### Manual exposure in Webcam mode

**Hardware verified on one Pocket 3.** An independent probe and the packaged app through MCP changed the following settings while USB video stayed live. Each test checked a separate read after the write. Values below are hexadecimal bytes. The manual values were restored before returning to Auto at 0 EV.

| Operation | Evidence |
| --- | --- |
| Select Manual | `02/1E 04 00` changed `02/1F` from `00 01 00` to `00 04 00`. The stored settings were ISO 50 and 1/100 s. |
| ISO 100 | `02/2A 03` gave `02/2B 00 03`. Restored ISO 50 with code `02`. |
| 1/60 s | `02/28 01 3C 80 00 00 00 00` gave `02/29 00 01 3C 80 00`. Restored the original `00 01 64 80 00` readback. |
| Live report | The independent `cam_expo_param` stream also reported ISO 100 and 1/60 s. In Auto use that stream for changing values. |

The [Pocket 3 mode notes](https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/handbook/src/content/docs/devices/pocket-3/modes.md#L131-L139) and [Osmo Client exposure reference](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L395-L415) guided the tests. The menus offer candidate codes, filtered to avoid exposures longer than a frame. Only the tested settings above have hardware evidence. No measurement of actual exposure time or sensor gain was made.

### Wireless microphone and channel controls

**Observed with one directly paired Mic 2.** Offsets below are zero-based, relative to the topic data or to the audio block after the response code. The owner changed mute and gain on the Pocket while USB audio was monitored. The Mac recording mute stayed off.

| Change | `cam_audio_status_v2` (114 bytes) | `02/A0` (success byte plus 27 bytes) |
| --- | --- | --- |
| Mute on, then off | Byte 27 went 10 → 11 → 10 in decimal. Byte 28 stayed 1. | Byte 17 went `90 → 92 → 90`. USB signal disappeared and returned. |
| Gain from 0 to +1 dB and back | Byte 37 tracked the adjustment, including a brief `FF` at −1 dB. | Byte 19 went `00 → 01 → 00`. |

**Verified writes.** The app requests a fresh block, checks it against the topic and changes only the selected byte. It sends the entire block to `02/9F` and checks another `02/A0` reply. Both probe and MCP tests confirmed mute on/off with loss and recovery of USB signal, and 0 → +1 → 0 dB. The owner read the −12 to +12 dB limits from the camera. The endpoints and acoustic gain were not measured. Unknown layouts and conflicting reports block writes.

A channel query `02/8E 00 01 20 00` returned `00 00 01 20 00 01 02` (Stereo). Writing `01 01 20 00 01 01` to the same command selected Mono. Separate reads confirmed Mono and restoration to Stereo. The mode alone cannot identify the active transmitter or prove distinct left and right signals. A vocal boost query for key `4C 00` returned `E3`. There is no control for it.

See the [OpenPocketCine audio notes](https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/handbook/src/content/docs/devices/pocket-3/settings.md#L141-L166), [OpenCine command definitions](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/Commands.swift#L414-L459) and [independent Swift fixtures](../Tests/PocketKitTests/NativeSettingsTests.swift).

### Automatic Wi-Fi connection

**Observed.** Bluetooth writes on FFF5 received pairing traffic on FFF4. A new random ID timed out without a visible prompt. This Mac reused its own previously approved diagnostic pairing ID locally. The Pocket returned `00 01` to `07/45`. After approval the app checks the network name against the selected camera, joins using [CoreWLAN](https://developer.apple.com/documentation/corewlan/cwinterface) and checks the camera name again over Wi-Fi. The passphrase stays out of app preferences, MCP and logs. macOS may remember the network.

Before Location authorization, CoreWLAN redacted network identifiers and association returned −3900. OpenPocket asks for access when needed to identify the network and never requests coordinates. A manual macOS join remains available. A directed scan could also miss the network while the access point started up. The app scans again after the connection window when the first scan returns no match.

**Verified scope.** An MCP join from another network succeeded. With auto-join enabled for this USB device, after Wi-Fi disassociation and app relaunch the Mac reconnected and the app reported live UHD video, Wi-Fi control, Auto WB, Auto exposure, Stereo, unmuted 0 dB and audio signal. Ethernet remained the default route. macOS may assist with saved-network association. First-time approval in the app, physical cable reconnection and a camera cold start remain unverified. No SD recording was started.

References include [Osmo Client pairing notes](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L104-L127) and [Bluetooth implementation](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/camlink/ble.py#L230-L284).

### Reading the monitor histogram

Left to right runs from black to white. A tall bar means many pixels share that channel value. Peaks touching an edge can be intentional, for example a black backdrop. Use clipping warnings to locate affected areas. The plot follows the current monitor grade before warning overlays. It cannot reveal sensor detail lost upstream.

**Regression test.** A synthetic ramp used each red code once, each populated green code twice and each populated blue code four times. Raw bins were correct. The former fixed display put 1/256 to 4/256 of the graph height against a gray background. The replacement excludes alpha and divides all RGB bins by one shared maximum using Core Image. The Metal test verifies 25, 50 and 100 occupied rows in the 100-row plot, including the last red bin. Scaling is per frame, so compare peak locations rather than absolute height across frames.

### When to test standalone Video

For desk capture the tested path uses the USB preview and Mac writer, camera Wi-Fi for control, and optionally Ethernet for the Mac’s internet route. The final build reconnected with a live UHD preview, Auto WB, ISO 3940, 1/30 s and zero compensation without manual refresh.

[DJI lists standalone Video up to 3840 × 2160 at 60 fps](https://www.dji.com/support/product/osmo-pocket-3?set_region=US) and identifies OTG as a way to export files to a phone. To compare capture options, exit Webcam mode and select ordinary Video on the Pocket. Use a separate power source if needed. Leave recording idle for the first check. Compare reported format, exposure, white balance and focus controls with the screen, then qualify wireless preview latency and stability. A later authorized SD test should check the actual file, cadence, color mode, audio, transfer and metadata. The [subsequent standalone trial](standalone.md) verified remote SD control, wireless preview and original MP4 retrieval. Latency and sustained performance remain unmeasured.
