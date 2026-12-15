# Wireless framing on the Pocket 3

Tested 15 December 2026 on one desk-mounted Pocket 3 in landscape Video mode. USB was unplugged. Ethernet stayed the Mac's default route. The camera served a 1280 × 720 Wi-Fi preview and reported 4K30 Normal for the SD recorder. Recording stayed idle throughout the movement and tracking trials. [Earlier SD tests](standalone.md) covered recording separately.

## Working procedure

1. Keep the head clear. Wait for a moving preview. Choose **Aim** and drag the image or use the arrow keys. The angles below the viewfinder come from the camera. For small corrections each arrow requests one degree.
2. Wait for the shot to settle. Choose **Track** and drag a box around the subject, corner to corner. Allow at least 9% of the image in each dimension. Disable radial correction or compare the original first. The white selection shows your request. The green rectangle shows DJI's current target.
3. Check what is actually inside the green box. Select **Stop tracking** and wait for idle before switching back to Aim. If control is lost, check tracking and recording on the Pocket itself. A disconnect can leave both running.

## Verified observations

- An independent diagnostic received roughly ten 49-byte gimbal reports per second from source 04, group 04, command 05. Signed little-endian pairs at offsets 4 and 0 followed pan and native pitch, in tenths of a degree. The upper two bits of byte 6 read 2.
- A relative +1° pan took the joint reading from 31.7° to 32.8°. A −1° command returned 31.6°. An absolute request for 32.7° read 32.7°. Native pitch changed from −176.3° to −177.3° on a one-degree tilt. After restoring both original targets the camera reported 31.7° and −176.3°.
- The packaged app accepted a separate MCP move from 19.3° / −11.8° to 20.3° / −10.8°. Feedback read 20.4° / −10.8°, then 19.2° / −11.8° after requesting the original pair. These short trials do not establish optical repeatability after remounting.
- The first two remote selections were made while framing was changing. Screenshots showed a background lock and a shoulder lock. A stable face selection at normalized top-left (0.455, 0.29), size (0.14, 0.27), produced a face-aligned box in successive screenshots. Pan ranged from 19.2° to 24.2° during the observation. The camera reported idle after stop. The app refused manual aim while tracking. The final build repeated the face lock with the subject nearly stationary. The preview advanced by 312 frames across sampled states and the camera again confirmed idle. The Mac sent a rectangle and rendered feedback. DJI ran the tracker.
- The test sampled MCP at the observed attitude cadence for one existing connection window (10.5 seconds) to allow movement. Status samples can repeat and are not counts of distinct camera messages. Screenshots contained private camera imagery and are excluded from the repository and release.

## Implementation and evidence

The motion payload for 04/14 to receiver 04 with flags 00 contains yaw, zero roll and native pitch as signed little-endian 16-bit values, then mode (04 relative, 05 absolute) and time in tenths of a second. Movement has no separate command confirmation here. Check physical feedback. The app uses absolute mode with at least the tested half second and increases time by distance using the [OpenPocketCine timing reference](https://github.com/erik-sutton95/OpenPocketCine/blob/8348c1cb91e1838e65ca0ee72199009c6f038b6a/docs/gimbal-controls.md#L42-L54). See [OpenCine target encoding](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/Commands.swift#L546-L568) and [Osmo Client's separate stick commands](https://github.com/luisreysan/osmo-client/blob/96cff353fb2ea582ed2e9835b183a82aeecf430b/docs/PROTOCOL.md#L792-L807). OpenPocket does not run a velocity stream.

The decoder recognizes only the measured [compact layout](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Tests/OpenCineDJITests/GimbalAttitudeLayoutTests.swift). Offset 20 gave −109.4° in this setup, inconsistent with the live view as a conventional display pitch. OpenPocket shows the difference between the nearest ±180° reference and native pitch. This is a relative scale with no horizon calibration. The app keeps native target pitch continuous near the wrap. Crossing the wrap has synthetic test coverage only.

The app accepts the [Follow family](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/GimbalWaypoint%2BDJI.swift#L31-L38) only, requires idle tracking and refuses feedback older than 0.3 seconds (three observed attitude intervals). Drag commands follow the report cadence plus a final release target. The drag scale assumes the [20 mm equivalent lens at 1×](https://www.dji.com/osmo-pocket-3/specs). The app allows pan −48…58° to stay in the shared region of DJI's published range and the [OpenCine joint convention](https://github.com/erik-sutton95/OpenCine/blob/61b04db48166ca7b766f5a85b3ed38948c11d47b/Sources/OpenCineDJI/GimbalReach.swift). Tilt is limited to −44…70° using that reference. These are software bounds. Neither the endpoints nor all handle orientations have been tested. If an aim packet is lost, the link can require reconnection instead of replaying a stale movement.

## Follow-up and limits

See [sustained recording and zoom](studio.md) and [wireless scenes](wireless-scenes.md). USB presets use a different reference and cannot be reused as Wi-Fi angles. Check next-day repeatability, intentional target loss, speech sync, thermal behavior, card splits and recovery after losing the Mac connection. Wi-Fi currently carries a camera audio indicator but no playable audio to the Mac.
