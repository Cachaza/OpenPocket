# OpenPocket Camera extension component

This standalone Swift component publishes one `OpenPocket Camera` CMIO device with a 1080p BGRA source stream and a matching sink stream, both at nominal 30 fps. The sink reports a one-buffer queue with one real buffer required to start: the extension has no frame transformation stage or intentional queue, and it waits for the host's first frame instead of fabricating one. It consumes sample buffers from its CMIO client and forwards each received buffer unchanged to the source stream, then notifies the sink client that the sequence was consumed. It does not capture from a physical camera.

Device ID: `A68D4F22-E684-45F9-B52D-2A85EF65DB92`

The host sender must feed the sink stream using 1920×1080 BGRA sample buffers. `Info.plist.template` sets the Mach service name to `$(TeamIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)`; the host activation request must use the extension bundle identifier chosen for the target. Keep the extension app-group entitlement aligned with that service name as shown in the template. The host app's system-extension-install entitlement belongs to the host target, not this extension.

## Using the installed OBS extension

The default build sends directly to the standard Core Media I/O output stream of the installed [OBS Virtual Camera](https://obsproject.com/kb/virtual-camera-troubleshooting). The identifier comes from OBSCameraDeviceUUID in its Info.plist. No OBS code is bundled. Do not start another sender on the same sink. The virtual video includes the look, orientation and mirror. It excludes sound, controls and guides.

On this Mac the OBS 32.2.1 device advertised a 1920 × 1080, 60 fps input to AVFoundation. OpenPocket sends frames as they arrive, at most 30 per second. The test sender produced red, green and blue fields. FFmpeg received 169 samples over six seconds, including the startup placeholder, then measured the three fields in order. This validates transport of synthetic frames. It does not verify end-to-end delay or live call quality.

To reproduce, enable the OBS extension, leave its sender idle and use `OPENPOCKET_TEST_OBS=1 swift test --filter VirtualOutputProbeTests` while a separate video client reads OBS Virtual Camera. This opt-in test sends only synthetic colors. Verify the colors in order on the receiver. The XCTest alone checks the sender.

## Optional native build

Prepare explicit macOS profiles for `org.openpocket.mac` and `org.openpocket.mac.camera` on the same team. Enable System Extension installation for the host and the matching app group for both targets. Set `SIGN_IDENTITY`, `CAMERA_HOST_PROFILE` and `CAMERA_EXTENSION_PROFILE` (absolute profile paths), then run `OUTPUT_DIR="$(mktemp -d)" Scripts/build.sh`. The script embeds both profiles, builds the SYSX bundle, signs inside out and verifies the result. Use an empty staging directory. Install the provisioned app in Applications, choose OpenPocket Camera in Record, request activation and approve it in System Settings. See [Apple’s installation requirements](https://developer.apple.com/documentation/systemextensions/installing-system-extensions-and-drivers).

The provisioned build path still needs validation with real profiles. The default local build uses ad hoc signing and omits the native system extension.

## Compile check

From the repository root, compile the standalone entry point to a temporary path:

```sh
xcrun swiftc \
  -target arm64-apple-macos14.0 \
  -framework CoreMediaIO \
  -framework CoreMedia \
  -framework CoreVideo \
  -framework Foundation \
  -o /tmp/OpenPocketCameraExtension \
  CameraExtension/main.swift
```

This verifies compilation only.

API references: [Creating a camera extension with Core Media I/O](https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o), [`consumeSampleBuffer(from:completionHandler:)`](https://developer.apple.com/documentation/coremediaio/cmioextensionstream/consumesamplebuffer%28from%3Acompletionhandler%3A%29), and [`send(_:discontinuity:hostTimeInNanoseconds:)`](https://developer.apple.com/documentation/coremediaio/cmioextensionstream/send%28_%3Adiscontinuity%3Ahosttimeinnanoseconds%3A%29).
