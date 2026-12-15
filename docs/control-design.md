# Camera controls and solo recording

## What the reference tells us

Craft Anything inspected control labels, symbols and localized resources in the same Pocket+ 2.0.6 (55) arm64 build identified in [interoperability](interoperability.md). The reference was not launched. These are static hints about interactions. They do not establish which controls appear together, the exact screen layout, the motor velocity curve or which actions are available with a given camera. No proprietary assets or implementation code were used.

| Static observations | OpenPocket decision |
| --- | --- |
| Joystick, arrow nudges, held input, precision modifier, dragging a shot and scrolling to zoom | A spring-return stick applies fractional intent at the existing feedback cadence. Arrows move one step. Preview drag anchors the starting pose and follows the pointer subject to device steps. Wheel zoom uses the measured raw interval and discards trackpad momentum. |
| Shot rail, stills, naming and transitions | Saved thumbnail strip with rename, delete confirmation, near-position indication, movement target and keyframe actions. Command plus a digit recalls the first nine entries, with further entries available in the Positions menu. No limit on saved positions from the shortcuts. |
| Preview-only grid and vertical framing guides, floating window state | Independent thirds, center and 9∶16 guides that follow the aspect-fitted image. Pin and focus mode work without changing the saved video. |
| Countdown, folder access, recording shortcuts and face tracking shortcut | Immediate recording by default, configurable start delay and cancellation. The timer, input, and file actions stay available with both panels hidden. |
| Histogram, clipped shadows/highlights, hand gestures, transition and storage-time state | The Look panel now includes an on-demand RGB histogram. Clipping indicators are available separately. Hands-free triggers need false-positive and cancellation testing. Remaining-time estimates require measured throughput per recording configuration. |

## Constraints and verification

- The Pocket 3 did not advertise relative movement. The stick sends absolute PT based on the latest observed pair, at most one advertised step per axis per feedback cycle. It uses no relative velocity request. Partial travel accumulates fractions. Release, loss of focus and leaving the panel clear the stick. A step already accepted by the camera can still complete.
- The observed zoom change from 100 to 110 produced 109. Requesting 101 stayed at 100. The coarse increment is therefore ten raw units, bounded by GET_MIN/MAX. The slider retains the device step. No optical multiplier is claimed.
- The base layout uses the measured 24-point regular button height, the prior 304-point inspector, a 96-point thumbnail and a quarter-scale UHD preview. The app compares the image sizes possible beside and above the inspector after allowing for the transport and positions strip. In an observed 1086 × 1041 tiled window, rotating the preview changed the three-column lower controls into a side inspector and rotating back restored them. Focus mode retained recording. These checks used native accessibility roles and frames, without screenshots or pixel analysis.
- The release build’s one-second start delay was cancelled without a file. A subsequent delayed take ended by quitting while recording. The [decoded HEVC file](evidence/quit-during-recording.txt) contained 139 UHD frames over 4.705 seconds with strictly increasing decode timestamps and decoded presentation times. The maximum measured presentation gap was 100 ms. The temporary file was deleted.
- Unit tests cover gesture orientation and reflection, fitted guide geometry, adaptive layout, stick release and reversal, zoom limits and immediate cancellation. Physical joystick feel, wheel direction on each pointing device, optical composition and visual polish still need an operator check.

## Craft Anything records

| Query | Evidence |
| --- | --- |
| Pointer, wheel, joystick and modifier hints | `ev_39e912e830fd245d9daa92c9761964aaeb6bf45e590fa01e8b653393e50b69c5` |
| English controls localization | `ev_c2128b0bb3e46d9a6885b652c09b32fcb193bccf823436ba3fcebd7e4d31cdea` |
| Guides and monitor modes | `ev_ac413bdf51d72827f67b8b6a0b9a01370995ddb44ecba1525ef62d4ea4c775fc` |
| Scene controls | `ev_55e8646840548c0c36b37f7ef2acc28f62a0486fa17027ff3a65dff9a7419a31` |
| Recording, countdown and shortcuts | `ev_fa8f917ed95aea1341834598a0bfff99adc1b7c2dba007a54a78c392d7dde45f` |
| Histogram and gesture state | `ev_bf12dabece5af032eb4ddbe506cf4e9495146cccf41dd21c70853ffd4d100a48` |
