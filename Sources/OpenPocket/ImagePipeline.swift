import AppKit
import CoreImage
import MetalKit
import PocketKit
import SwiftUI
import Vision

enum FilmStyle: String, CaseIterable {
    case original = "Original", chrome = "Chrome", fade = "Fade", mono = "Mono", noir = "Noir"
    case warm = "Warm", cool = "Cool", vivid = "Vivid", instant = "Instant"
    var filter: String? {
        switch self {
        case .original, .warm, .cool: nil
        case .vivid: "CIPhotoEffectProcess"
        default: "CIPhotoEffect" + rawValue
        }
    }
}

struct Look {
    var style = FilmStyle.original
    var intensity = 1.0
    // CITemperatureAndTint's neutral reference is D65 [6500, 0].
    static let neutral = 6500.0
    var temperature = neutral
    var shadows = 0.0
    var highlights = 1.0
    var vibrance = 0.0
    var compareOriginal = false
    var cube: Cube?
    var exposure = 0.0
    var saturation = 1.0
    var contrast = 1.0
    var radial = 0.0
    var mirror = false
    var turns = 0
    var bake = false
    var gestures = false

    func apply(_ image: CIImage, warp: CIWarpKernel?) -> CIImage {
        var result = image
        if radial != 0, let warp {
            let box = image.extent
            let center = CIVector(x: box.midX, y: box.midY)
            let radius = hypot(box.midX, box.midY)
            result = warp.apply(extent: box, roiCallback: { _,_ in box }, image: result.clampedToExtent(),
                                arguments: [center, radius, radial])?.cropped(to: box) ?? result
        }
        if temperature != Self.neutral {
            result = result.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: temperature, y: 0),
                "inputTargetNeutral": CIVector(x: Self.neutral, y: 0)])
        }
        if exposure != 0 { result = result.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: exposure]) }
        if contrast != 1 || saturation != 1 {
            result = result.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: contrast, kCIInputSaturationKey: saturation])
        }
        if shadows != 0 || highlights != 1 {
            result = result.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputShadowAmount": shadows, "inputHighlightAmount": highlights])
        }
        if vibrance != 0 {
            result = result.applyingFilter("CIVibrance", parameters: [kCIInputAmountKey: vibrance])
        }
        guard intensity > 0 else { return result }
        let base = result
        if let cube {
            result = result.applyingFilter("CIColorCubeWithColorSpace", parameters: [
                "inputCubeDimension": cube.dimension, "inputCubeData": cube.rgba,
                "inputColorSpace": CGColorSpace(name: CGColorSpace.itur_709)!])
        } else if style == .warm || style == .cool {
            // Nominal D50 and D75 daylight points relative to our D65 neutral.
            result = result.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: Self.neutral, y: 0),
                "inputTargetNeutral": CIVector(x: style == .warm ? 5000 : 7500, y: 0)])
        } else if let filter = style.filter {
            result = result.applyingFilter(filter)
        } else { return base }
        if intensity < 1 {
            result = base.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: result, kCIInputTimeKey: intensity])
        }
        return result.cropped(to: image.extent)
    }
    mutating func resetAdjustments() {
        temperature = Self.neutral
        exposure = 0; contrast = 1; saturation = 1; shadows = 0
        highlights = 1; vibrance = 0; radial = 0; intensity = 1
        compareOriginal = false
    }
    /// Only the receiver's display path uses the monitoring conversion.
    /// Keep a converted, ungraded base for the live look filmstrip.
    func wirelessPreview(_ frame: CIImage, color: PocketColor?, conversion: Cube?,
                         sameLUT: Bool, warp: CIWarpKernel?) -> (output: CIImage, base: CIImage) {
        let convert = color == .dLogM && conversion != nil
        let base = convert ? Look(cube: conversion).apply(frame, warp: nil) : frame
        var monitor = self
        if convert && sameLUT { monitor.cube = nil }
        let visible = compareOriginal ? frame : monitor.apply(base, warp: warp)
        return (preview(visible), preview(base))
    }

    func preview(_ image: CIImage) -> CIImage {
        let orientation: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
        let turned = image.oriented(orientation[turns])
        return mirror ? turned.oriented(.upMirrored) : turned
    }
}

struct PreviewFrame {
    enum Source: String { case usb, wifi }
    let image: CIImage
    let source: Source
    let rotation: Int
    let mirror: Bool
    let published: ContinuousClock.Instant
    let id: UInt64
}

/// Keep one current frame. The display, face detector and writer run independently.
final class ImagePipeline {
    let device: MTLDevice
    let context: CIContext
    let warp: CIWarpKernel?
    let clipping: CIColorKernel?
    private let lock = NSLock()
    private var latest: PreviewFrame?
    private var frameID: UInt64 = 0
    private var original: CIImage?
    private let analysis = DispatchQueue(label: "org.openpocket.vision", qos: .userInitiated)
    private let available = DispatchSemaphore(value: 1)
    var onHand: ((HandCue?, Double) -> Void)?
    var onFaces: (([CGRect]) -> Void)?

    init() {
        device = MTLCreateSystemDefaultDevice()!
        context = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        let source = """
        #include <CoreImage/CoreImage.h>
        using namespace metal;
        extern "C" { namespace coreimage {
        [[stitchable]] float2 radialWarp(float2 center, float radius, float k, destination dest) {
            float2 d = dest.coord() - center;
            float r2 = dot(d,d)/(radius*radius);
            return center + d * (1.0f + k*r2) / max(1.0f,1.0f+k);
        }
        }}
        """
        // The SDR monitor range is [0,1]. Mark a saturated channel red
        // and all channels at black blue. Never apply this to the movie.
        let warningSource = """
        #include <CoreImage/CoreImage.h>
        using namespace metal;
        extern "C" { namespace coreimage {
        [[stitchable]] float4 warnings(sample_t pixel) {
            float peak = max(pixel.r, max(pixel.g, pixel.b));
            if (peak >= 1.0f) return float4(1,0,0,1);
            if (peak <= 0.0f) return float4(0,0,1,1);
            return pixel;
        }
        }}
        """
        clipping = device.supportsDynamicLibraries
            ? (try? CIKernel.kernels(withMetalString: warningSource))?.first as? CIColorKernel : nil
        warp = device.supportsDynamicLibraries
            ? (try? CIKernel.kernels(withMetalString: source))?.first as? CIWarpKernel : nil
    }

    // Display contrast edges in green, using the Core Image default edge
    // intensity. This indicates texture, never autofocus confirmation.
    static func focusEdges(_ image: CIImage) -> CIImage {
        let edges = image.clampedToExtent().applyingFilter("CIEdges").cropped(to: image.extent)
        return CIImage(color: CIColor(red: 0, green: 1, blue: 0)).cropped(to: image.extent)
            .applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: edges])
    }

    // Match the monitor's existing 100-point plot and one bin per 8-bit value.
    static let histogramHeight: CGFloat = 100
    static func histogramBins(_ frame: CIImage) -> CIImage {
        // The Metal context works in linear light. Bin monitor code values
        // so an sRGB 128 gray lands at 128 instead of linear bin 55.
        frame.applyingFilter("CILinearToSRGBToneCurve").applyingFilter("CIAreaHistogram", parameters: [
            kCIInputExtentKey: CIVector(cgRect: frame.extent), "inputCount": Int(UInt8.max) + 1
        ])
    }
    static func histogram(_ frame: CIImage) -> CIImage {
        let bins = histogramBins(frame)
        // The fourth channel counts alpha values. Compositing over black
        // preserves raw RGB counts and excludes the opaque-pixel spike.
        let rgb = bins.composited(over: CIImage(color: .black).cropped(to: bins.extent))
        let peak = rgb.applyingFilter("CIAreaMaximum", parameters: [kCIInputExtentKey: CIVector(cgRect: bins.extent)])
            .applyingFilter("CIMaximumComponent").clampedToExtent()
        // Divide all three channels by the same peak to preserve their ratios.
        let bars = peak.applyingFilter("CIDivideBlendMode", parameters: [kCIInputBackgroundImageKey: rgb])
            .cropped(to: bins.extent).clampedToExtent()
        let h = histogramHeight
        let ramp = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: 0, y: h),
            "inputColor0": CIColor.black, "inputColor1": CIColor.white
        ])!.outputImage!
        // One row of coverage at each bar tip. Keep the plot on the GPU.
        return ramp.applyingFilter("CISubtractBlendMode", parameters: [kCIInputBackgroundImageKey: bars])
            .cropped(to: CGRect(x: 0, y: 0, width: bins.extent.width, height: h))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: h, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: h, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: h, w: 0)
            ]).applyingFilter("CIColorClamp")
    }

    func publish(_ image: CIImage?, original: CIImage? = nil, source: PreviewFrame.Source = .usb,
                 look: Look = Look(), at time: ContinuousClock.Instant = .now) {
        lock.withLock {
            frameID &+= 1
            latest = image.map { PreviewFrame(image: $0, source: source, rotation: look.turns * 90,
                                              mirror: look.mirror, published: time, id: frameID) }
            self.original = original
        }
    }
    func profileFrame() -> CIImage? { lock.withLock { original } }
    func freshOriginal(for source: PreviewFrame.Source) -> CIImage? {
        lock.withLock {
            guard let latest, latest.source == source,
                  latest.published.duration(to: .now) <= .seconds(WirelessPose.freshness) else { return nil }
            return original
        }
    }
    func frame() -> CIImage? { lock.withLock { latest?.image } }
    func freshFrame(for source: PreviewFrame.Source) -> PreviewFrame? {
        // A framing decision should expire as soon as the corresponding gimbal feedback does.
        lock.withLock {
            guard let latest, latest.source == source,
                  latest.published.duration(to: .now) <= .seconds(WirelessPose.freshness) else { return nil }
            return latest
        }
    }

    func previewJPEG(_ frame: PreviewFrame) throws -> (data: Data, size: CGSize) {
        // Match the Pocket's 720p wireless preview, also for rotated 4K USB input.
        let extent = frame.image.extent
        let scale = min(1, CGFloat(Resolution.small.size.0) / max(extent.width, extent.height))
        let image = frame.image.settingProperties([:]).transformed(by: .init(scaleX: scale, y: scale))
        guard let data = context.jpegRepresentation(of: image, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else {
            throw PocketError("Could not encode the live preview as JPEG.")
        }
        return (data, image.extent.size)
    }
    func thumbnail(width: CGFloat) throws -> Data {
        guard let current = frame() else { throw PocketError("Wait for a live preview before saving.") }
        let scale = width / current.extent.width
        let image = current.transformed(by: .init(scaleX: scale, y: scale))
        guard let data = context.jpegRepresentation(of: image, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else {
            throw PocketError("Could not encode the preview thumbnail.")
        }
        return data
    }

    func detect(_ buffer: CVPixelBuffer, faces: Bool, hands: Bool, time: Double) {
        guard available.wait(timeout: .now()) == .success else { return }
        analysis.async { [self] in
            defer { available.signal() }
            let request = VNDetectFaceRectanglesRequest()
            let hand = VNDetectHumanHandPoseRequest()
            hand.maximumHandCount = 1 // Only one operator triggers a take.
            var requests: [VNRequest] = []
            if faces { requests.append(request) }
            if hands { requests.append(hand) }
            do {
                try VNImageRequestHandler(cvPixelBuffer: buffer).perform(requests)
                if faces { onFaces?(request.results?.map(\.boundingBox) ?? []) }
                if hands {
                    let size = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
                    onHand?(try hand.results?.first.flatMap { try HandCue.recognize($0, size: size) }, time)
                }
            } catch {
                if faces { onFaces?([]) }
                if hands { onHand?(nil, time) }
            }
        }
    }
}

final class CameraSurface: MTKView {
    var onZoom: ((Int) -> Void)?
    var grabCursor: NSCursor? {
        didSet { if grabCursor != oldValue { window?.invalidateCursorRects(for: self) } }
    }
    override func resetCursorRects() {
        super.resetCursorRects()
        if let grabCursor { addCursorRect(visibleRect, cursor: grabCursor) }
    }
    private var scrollTravel: CGFloat = 0

    override func scrollWheel(with event: NSEvent) {
        // Ignore trackpad inertia after fingers leave the surface.
        guard event.momentumPhase.isEmpty, abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return }
        if event.phase == .began { scrollTravel = 0 }
        if event.hasPreciseScrollingDeltas {
            // One regular macOS button height of finger travel per coarse zoom step.
            scrollTravel += event.scrollingDeltaY
            let stride = StudioLayout.unit
            guard abs(scrollTravel) >= stride else { return }
            onZoom?(scrollTravel > 0 ? 1 : -1)
            scrollTravel.formTruncatingRemainder(dividingBy: stride)
        } else {
            onZoom?(event.scrollingDeltaY > 0 ? 1 : -1)
        }
    }
}

struct Viewfinder: NSViewRepresentable {
    let zoom: (Int) -> Void
    let inspect: CGPoint?
    let pipeline: ImagePipeline
    var grabCursor: NSCursor?
    var histogram = false
    var warnings = false
    var peaking = false
    func makeCoordinator() -> Renderer { Renderer(pipeline, histogram: histogram) }
    func makeNSView(context: Context) -> CameraSurface {
        let view = CameraSurface(frame: .zero, device: pipeline.device)
        view.framebufferOnly = false
        view.delegate = context.coordinator
        view.autoResizeDrawable = true
        return view
    }
    func updateNSView(_ view: CameraSurface, context: Context) {
        view.grabCursor = grabCursor
        view.onZoom = inspect == nil ? zoom : nil
        context.coordinator.inspect = inspect
        context.coordinator.warnings = warnings
        context.coordinator.peaking = peaking
    }

    final class Renderer: NSObject, MTKViewDelegate {
        let pipeline: ImagePipeline
        let queue: MTLCommandQueue
        var peaking = false { didSet { if peaking != oldValue { last = nil } } }
        var warnings = false { didSet { if warnings != oldValue { last = nil } } }
        var inspect: CGPoint? { didSet { if inspect != oldValue { last = nil } } }
        var last: CIImage?
        var size = CGSize.zero
        let histogram: Bool
        init(_ pipeline: ImagePipeline, histogram: Bool) {
            self.histogram = histogram
            self.pipeline = pipeline
            queue = pipeline.device.makeCommandQueue()!
        }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { last = nil }
        func draw(in view: MTKView) {
            guard let frame = pipeline.frame(), frame !== last || size != view.drawableSize,
                  let drawable = view.currentDrawable, let command = queue.makeCommandBuffer() else { return }
            size = view.drawableSize
            last = frame
            let rect = CGRect(origin: .zero, size: size)
            let display: CIImage
            if histogram {
                display = ImagePipeline.histogram(frame)
            } else if let inspect {
                display = frame.cropped(to: ControlInput.inspectionCrop(source: frame.extent, drawable: size, point: inspect))
            } else { display = frame }
            let marked = warnings ? pipeline.clipping?.apply(extent: display.extent, arguments: [display]) ?? display : display
            let scale = min(size.width / display.extent.width, size.height / display.extent.height)
            let monitor = peaking ? ImagePipeline.focusEdges(marked) : marked
            let fitted = monitor.transformed(by: .init(scaleX: scale, y: scale))
            let centered = fitted.transformed(by: .init(translationX: rect.midX - fitted.extent.midX,
                                                         y: rect.midY - fitted.extent.midY))
            let image = centered.composited(over: CIImage(color: .black).cropped(to: rect))
            pipeline.context.render(image, to: drawable.texture, commandBuffer: command, bounds: rect,
                                    colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            command.present(drawable)
            command.commit()
        }
    }
}
