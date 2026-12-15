import AVFoundation
import ImageIO

/// Only image metadata explicitly supplied by the device is a sensor reading.
/// Frame duration, UVC gain and the software grade are not substitutes.
struct CameraReadings: Equatable {
    let shutter: Double?
    let iso: Int?
    let whiteBalance: String?
    let aperture: Double?

    init(properties: [String: Any]) {
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        shutter = (exif?[kCGImagePropertyExifExposureTime as String] as? NSNumber)?.doubleValue
        iso = (exif?[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber])?.first?.intValue
        aperture = (exif?[kCGImagePropertyExifFNumber as String] as? NSNumber)?.doubleValue
        switch (exif?[kCGImagePropertyExifWhiteBalance as String] as? NSNumber)?.intValue {
        case 0: whiteBalance = "Auto"
        case 1: whiteBalance = "Manual"
        default: whiteBalance = nil
        }
    }
}
