import AVFoundation

let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified).devices
print("camera authorization", AVCaptureDevice.authorizationStatus(for: .video).rawValue)
for device in devices where device.localizedName.range(of: "pocket", options: .caseInsensitive) != nil {
    print(device.localizedName, device.modelID)
    print("Focus point", device.isFocusPointOfInterestSupported,
          "lock", device.isFocusModeSupported(.locked), "auto", device.isFocusModeSupported(.autoFocus),
          "continuous", device.isFocusModeSupported(.continuousAutoFocus))
    print("Exposure point", device.isExposurePointOfInterestSupported,
          "lock", device.isExposureModeSupported(.locked), "auto", device.isExposureModeSupported(.autoExpose),
          "continuous", device.isExposureModeSupported(.continuousAutoExposure))
    print("White balance lock", device.isWhiteBalanceModeSupported(.locked),
          "auto", device.isWhiteBalanceModeSupported(.autoWhiteBalance),
          "continuous", device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance))
    for (index, format) in device.formats.enumerated() {
        let description = format.formatDescription
        let size = CMVideoFormatDescriptionGetDimensions(description)
        let code = CMFormatDescriptionGetMediaSubType(description)
        let ranges = format.videoSupportedFrameRateRanges.map { "\($0.minFrameRate)...\($0.maxFrameRate)" }
        print(index, size.width, size.height, String(format: "%08x", code), ranges)
    }
}
