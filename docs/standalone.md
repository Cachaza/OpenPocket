# Pocket 3 standalone Video over Wi-Fi

## What worked on 15 December 2026

One Pocket 3 in ordinary Video mode, USB unplugged, direct camera Wi-Fi and Ethernet for the Mac's default route. The operator approved settings changes and a short SD test. An independent packet probe and the packaged Swift app each recorded a short take. Both originals stayed on the card. Only the second was kept on the Mac. No proprietary application code or assets are included.

| Measurement | Independent probe | OpenPocket through MCP |
| --- | --- | --- |
| Video format | Camera code 10/03, 4K30 | Same, with 1280 × 720 H.264 monitor |
| SD recording | Idle → Starting → Recording → Stopping → Idle | Recording and idle confirmed separately, with 62 decoded preview pictures between recording confirmation and elapsed second 2 |
| Profile | Normal → D-Log M → Normal | Same |
| Retrieved original | 23,554,602 bytes, 61 frames, 2.035367 s | 25,006,249 bytes, 66 frames, 2.202200 s |
| Video stream | HEVC Main 10, 3840 × 2160, 30000/1001 fps, 85,725,228 bit/s | HEVC Main 10, 3840 × 2160, 30000/1001 fps, 84,315,578 bit/s |
| Audio stream | 48 kHz AAC | 48 kHz two-channel AAC at 317,373 bit/s |

The app imported the second MP4 from the Pocket. The local size matched the SD listing. FFmpeg decoded both main tracks to a null sink without an error. Repeating the import refused to replace the file. The 10-bit result comes from stream metadata. D-Log M was confirmed by camera status and readback. A codec or colour tag alone cannot prove a particular transfer function. A subsequent FFmpeg astats check of the imported app clip measured a peak of −29.63 dBFS and RMS of −41.46 dBFS in each channel. Both carried signal. The source microphone, speech clarity, subjective image quality, lip sync, focus and preview latency remain unverified.

Reproduce the file checks with a downloaded original. FFmpeg is an external diagnostic and is not bundled or required at runtime.

```sh
ffprobe -v error -show_entries stream=codec_name,profile,width,height,pix_fmt,avg_frame_rate,duration,sample_rate,channels,nb_frames,bit_rate -of compact "$clip"
ffmpeg -v error -xerror -i "$clip" -map 0:v:0 -map 0:a:0 -f null -
```

## Control evidence

All command, response and payload bytes below are hex. Offsets and lengths are decimal.

* The 60-byte `02/80` status field at offset 57 was `23` in Webcam and `01` in Video. Byte 4 was 1 in both. The app requires ordinary Video, outside playback, before enabling SD controls. The `02/19` reply was `00 10 03 00 00 04` in Video. This is the requested SD format. The app reads it and leaves format selection to the operator.
* `02/1F` returned `00 01 00` in Auto. After entering Manual, the camera recalled ISO 50 and 1/50 s. Both probe and MCP verified ISO 100 and 1/60 s and restored the stored values before returning to Auto. Direct readbacks included `02/2B 00 03` and `02/29 00 01 3C 80 00`. The exposure topic independently showed the changing ISO and reciprocal shutter. Auto compensation was +2/3 EV before and after. Auto WB retained its stored 4200 K. Settings can differ between Webcam and Video.
* `02/42 3D` returned success. The separate `02/43` reply was `00 3D`. The 16-byte `cam_image_effect` topic changed at offset 2 from `00` to `3D` and back on restoration. Normal and D-Log M worked. HLG (`3C`) is reference-derived and untested here. Recordings used Auto exposure after the manual checks.
* `02/02 01` and `02/02 00` each returned `00`. The app confirms actual state using the top two bits of status byte 0. Byte 2 bit 3 showed file writing during stop. The probe saw 55,765 → 55,739 MiB reported free. Elapsed seconds are the low two bytes at offset 29. Reading four bytes wrongly produced 33,554,432 at idle because byte 32 was `02`. A timeout means unknown. Loss of the Mac connection can leave the Pocket recording.
* The app requests the newest microSD item via `00/26` using cursor 1 and page size 1. This camera sent a 318-byte final `00/27` data chunk with a 308-byte manifest. The path length included the tag and length bytes while the filename length excluded them. The importer requires a matching MP4 name and DCIM path, downloads directly from the camera, rejects redirects and checks byte count and a readable video track before publishing the local file. No gallery mode change or delete request is used. Split recordings, arbitrary names and multi-chunk manifests need separate support.

The field hypotheses came from [Osmo Client control and format notes](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L369-L476), its [status and media survey](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L545-L729) and [OpenPocketCine’s Pocket 3 measurements](https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/handbook/src/content/docs/devices/pocket-3/media.md#L9-L43).

## Preview and recovery

The [Pocket-specific sequence](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L769-L787) and [OpenCine receiver notes](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/Commands.swift#L207-L220) guided encoder registration. `02/68 08` went to receiver 01 and `09/A8` to 08. The latter returned `E0` both with no stream in Webcam and with real video in Video. The app counts decoded pictures. The reply alone is inconclusive.

[Transport and picture framing](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L227-L345) informed the independent Swift implementation. Type 2 datagrams had a 12-byte routing header after the link header, then a 16-byte picture header on the first fragment. The probe observed a separate 40-byte parameter set picture followed by an IDR. Sequence gaps discard incomplete pictures. [VideoToolbox](https://developer.apple.com/documentation/videotoolbox/vtdecompressionsession) decodes the H.264 slices. Decoded images use the existing Metal and Core Image monitor, bypassing the USB writer. Wireless monitoring has no audio playback.

A dropped command packet once prevented all later commands. During setup and standalone Video, OpenPocket retains the unacknowledged datalink packets, re-delivers identical sequence numbers after the reference 0.3 s interval, and expires the session on the existing command watchdog. Manual aim packets are excluded from retransmission. Commands never cross a reconnect. A rapid reconnection also sometimes joined a stream of predicted pictures. VideoToolbox returned −12909. The app pauses encoder presence until the old stream goes quiet and requests a fresh stream. Live preview recovered in a restart test. One earlier attempt timed out. Use reconnect if necessary and always check the camera if SD state is missing.

## Follow-up and limits

See the [twenty-minute test and transfer evidence](studio.md), [wireless presets](wireless-scenes.md) and [camera tracking](wireless-framing.md). Longer takes, thermal limits, 4K60, HLG, power cycles and other firmware require validation. Keyframes, Mac microphone mixing and local recording remain in the USB workflow. Monitor effects never modify an SD original.
