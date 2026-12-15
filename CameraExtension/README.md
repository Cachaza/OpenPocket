# OpenPocket Camera extension component

This standalone Swift component publishes one `OpenPocket Camera` CMIO device with a 1080p BGRA source stream and a matching sink stream, both at nominal 30 fps. The sink reports a one-buffer queue with one real buffer required to start: the extension has no frame transformation stage or intentional queue, and it waits for the host's first frame instead of fabricating one. It consumes sample buffers from its CMIO client and forwards each received buffer unchanged to the source stream, then notifies the sink client that the sequence was consumed. It does not capture from a physical camera.

Device ID: `A68D4F22-E684-45F9-B52D-2A85EF65DB92`

The host sender must feed the sink stream using 1920×1080 BGRA sample buffers. `Info.plist.template` sets the Mach service name to `$(TeamIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)`; the host activation request must use the extension bundle identifier chosen for the target. Keep the extension app-group entitlement aligned with that service name as shown in the template. The host app's system-extension-install entitlement belongs to the host target, not this extension.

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

This verifies the Swift source against the macOS SDK. It does not create a signed `.systemextension` bundle or install/activate it. For app integration, use a macOS System Extension target, process the Info.plist and entitlements templates with the target's bundle identifier and team prefix, and embed the resulting bundle in the host app's `Contents/Library/SystemExtensions` directory. The host app handles activation and its sample-buffer sender.

API references: [Creating a camera extension with Core Media I/O](https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o), [`consumeSampleBuffer(from:completionHandler:)`](https://developer.apple.com/documentation/coremediaio/cmioextensionstream/consumesamplebuffer%28from%3Acompletionhandler%3A%29), and [`send(_:discontinuity:hostTimeInNanoseconds:)`](https://developer.apple.com/documentation/coremediaio/cmioextensionstream/send%28_%3Adiscontinuity%3Ahosttimeinnanoseconds%3A%29).
