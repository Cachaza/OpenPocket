import Foundation
import ImageIO
import CoreGraphics

/// A 3D .cube with an RGB unit domain and red changing fastest, as CIColorCube expects.
public struct Cube: Sendable {
    public let dimension: Int
    public let rgba: Data
    public init(text: String, supported: ClosedRange<Int>) throws {
        var dimension: Int?
        var values = [Float]()
        for (index, line) in text.components(separatedBy: .newlines).enumerated() {
            let words = line.prefix { $0 != "#" }.split(whereSeparator: { $0.isWhitespace })
            guard let first = words.first else { continue }
            let error = PocketError("Invalid 3D .cube on line \(index + 1). Export a unit-domain RGB cube.")
            switch first {
            case "TITLE": continue
            case "LUT_3D_SIZE":
                guard dimension == nil, words.count == 2, let n = Int(words[1]) else { throw error }
                guard supported.contains(n) else {
                    throw PocketError("Core Image accepts cube sizes \(supported), requested \(n). Export a supported size.")
                }
                dimension = n
            case "DOMAIN_MIN", "DOMAIN_MAX":
                let expected: Float = first == "DOMAIN_MIN" ? 0 : 1
                guard words.count == 4, words.dropFirst().allSatisfy({ Float($0) == expected }) else { throw error }
            default:
                guard dimension != nil, words.count == 3 else { throw error }
                for word in words {
                    guard let f = Float(word), f.isFinite else { throw error }
                    values.append(f)
                }
                values.append(1)
            }
        }
        guard let n = dimension else { throw PocketError("Missing LUT_3D_SIZE. Choose a 3D .cube file.") }
        guard values.count / 4 == n*n*n else {
            throw PocketError("Expected \(n*n*n) RGB entries, found \(values.count / 4). Re-export the LUT.")
        }
        self.dimension = n
        rgba = values.withUnsafeBytes { Data($0) }
    }
}

extension Cube {
    /// Opaque PNG atlas. Each blue slice has red increasing left to right and
    /// green increasing top to bottom. Blue advances across tiles, then down.
    public init(png url: URL, supported: ClosedRange<Int>, hald: Bool = false) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String:Any],
              let w = info[kCGImagePropertyPixelWidth as String] as? Int,
              let h = info[kCGImagePropertyPixelHeight as String] as? Int else {
            throw PocketError("Could not read the PNG LUT. Choose an RGB atlas.")
        }
        guard let n = supported.first(where: { n in
            n > 0 && w % n == 0 && h % n == 0 && w / n <= n && h / n <= n && (w / n) * (h / n) == n
        }) else {
            throw PocketError("PNG is \(w) × \(h). Export N blue tiles of N × N pixels, with N in \(supported).")
        }
        guard !hald || w == h else { throw PocketError("Hald PNG must be square. Received \(w) × \(h). Use PNG atlas for strips.") }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.bitsPerComponent == UInt8.bitWidth else {
            throw PocketError("This importer requires an 8-bit PNG. Export an 8-bit RGB atlas or a 3D .cube.")
        }
        var pixels = [UInt8](repeating: 0, count: w*h*4)
        try pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                throw PocketError("Unable to decode the PNG. Choose a smaller LUT.")
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        var values = [Float]()
        values.reserveCapacity(pixels.count)
        for blue in 0..<n {
            let origin = (blue / (w/n)) * n * w + (blue % (w/n)) * n
            for green in 0..<n {
                for red in 0..<n {
                    // Hald stores the entire cube as a linear red-fastest stream.
                    let i = (hald ? (blue*n + green)*n + red : origin + green*w + red)*4
                    guard pixels[i+3] == UInt8.max else { throw PocketError("Export the PNG LUT without transparency.") }
                    for c in pixels[i...i+3] { values.append(Float(c) / Float(UInt8.max)) }
                }
            }
        }
        dimension = n
        rgba = values.withUnsafeBytes { Data($0) }
    }
}
