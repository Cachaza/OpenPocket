# Wireless scenes and recording presets

## Save and recall

1. Mount the Pocket with the head clear. Use a unique Pocket Wi-Fi name. Connect in ordinary Video mode and wait for a live preview. Stop ActiveTrack, select **Aim** and frame the shot.
2. Open **Automate**. Once the head settles, enter a scene name and save. A scene stores measured wireless pan and tilt, zoom when reported, a preview thumbnail and the active video format. Saved USB positions stay separate.
3. For a recording preset, select **Include camera settings** first. Auto exposure stores compensation. Manual stores ISO and reciprocal shutter. Both include the native colour profile, white balance and audio channel layout. Compatible transmitter feedback adds gain and mute. Check the summary before recalling a preset, especially when it includes mute.
4. Click a thumbnail to apply it. The Pocket can move. Wait for confirmation and check actual framing and sound. Recall never starts recording. The app requires the same camera name, format and frame rate. Set the format on the Pocket if it changed.
5. **Cancel recall** prevents further commands. Already sent changes can take effect. On mismatch, timeout or disconnect, verify the camera directly. The app cannot atomically roll back camera changes.

**Include camera settings** also saves AF-S or AF-C when the Pocket reports it. Recall waits for a known mode before changing settings. Older presets without a mode leave autofocus alone. Automatic framing restoration never switches autofocus.

The thumbnail captures the Mac preview, including its current appearance. This does not save monitor effects or burn them into SD originals. A preset does not change SD resolution, frame rate, focus point, tracking target, local audio routing or Mac recording settings.

## Automatic restoration

**Restore last framing on connection** is opt-in per Pocket Wi-Fi name and can move the camera each time OpenPocket connects. It remembers the last settled framing in Aim, including zoom when available. It never restores microphone, colour or exposure settings automatically. Turn it off before remounting or sharing a camera. Keep the gimbal clear and use the same mount and orientation.

The app waits for a live standalone preview, idle tracking, idle SD recorder, compatible gimbal readings and matching format. If the camera is busy or tracking during connection, it skips the automatic move. A manual move supersedes a pending automatic recall. A failed restore preserves the last target until manual aiming resumes. Wi-Fi names can be changed or duplicated. The name is a local storage key, not authenticated hardware identity. If two devices share a name, disable automatic restore and assign distinct names.

**Local data** lives in `~/Library/Application Support/OpenPocket/WirelessScenes` as atomic JSON files keyed by a SHA-256 digest of the name returned by the Pocket. They include JPEG thumbnails that can show private surroundings. Deleting a scene removes its thumbnail from that file. Keep these files private and out of shared diagnostics. The MCP scene list exposes names, IDs, settings summaries and framing without image bytes.

## Automation

- Read `status` for `wirelessCanSave`, `wirelessCanSaveSettings`, `wirelessScenes`, `wirelessSceneBusy`, `wirelessSceneStatus` and `wirelessAutoRestore`.
- Call `save_wireless_scene` with `{"name":"Desk","includeSettings":true}`. Omit `includeSettings` for framing only.
- Call `recall_wireless_scene` with an `id` from the connected camera’s `wirelessScenes` list. Wait for `wirelessSceneBusy` to clear and inspect the status, measured angles, zoom and settings. A command returning successfully can mean it is still applying.
- Use `stop_wireless_scene` to cancel the remaining sequence. Set `wireless_restore` with `enabled: true` to remember the settled framing on a clear mount. Use `enabled: false` to disarm future automatic motion.

## Evidence and validation

The [wireless trials](wireless-framing.md) observed one tenth of a degree of pan variation on recall. The app accepts that tolerance on each axis and one native zoom step. A stable view requires the link's existing three-report freshness window. The movement timeout is the encoded move duration plus the standard command reply window. Native changes use the [existing camera readbacks](standalone.md) one at a time, with exposure mode before ISO and shutter. Final feedback must also match before success.

The automated tests use temporary storage and synthetic data. They cannot establish optical repeatability. Before relying on it, save a static reference in Aim, reframe, recall it, compare edges against the thumbnail, reconnect and restart. Repeat with zoom and a full preset. Check the Pocket's ISO, shutter or EV, WB, colour and transmitter controls. Verify cancellation, missing transmitter, changed format, tracking and SD recording suppress incompatible actions. Compare the same shot after a power cycle and again the next day. Keep a note of any mount changes.

## Desk test

With the Pocket in standalone Video at 4K30, the Mac saved a Desk thumbnail at 19.2° pan, −11.8° tilt, 1× zoom, Normal, Auto +⅔ EV, Auto WB, Stereo, unmuted and +1 dB. The camera accepted centre focus and reported 1.1014× after requesting 1.1×. We changed gain to 0, compensation to +⅓ EV and colour to D-Log M. The zoom returned to 1× during those changes. The head read 20.3° before recall. The app confirmed the preset at 19.1° / −11.8°, Normal, +⅔ EV and +1 dB. This particular recall did not require a separate zoom write. Acknowledged focus was not optically verified.

For automatic restoration we armed recall at 19.2°, requested a one-degree change and disconnected before the new shot settled. On relaunch and Wi-Fi reconnection, feedback showed 20.2°, then automatic recall applied and confirmed 19.1° / −11.8° at 1×. We disarmed automatic recall after the test. In a separate zoom recall, the scene persisted across launch. The first request had incomplete camera settings and was refused. After refreshing settings, recall restored 1.1014× to 1× and confirmed 19.2° / −11.8°. If the camera has not reported all settings, use Refresh before recalling a full preset. Reconnection can take time while the Pocket restarts its preview encoder.
