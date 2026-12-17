import SwiftUI
import CoreImage
import CryptoKit
import PocketKit

/// Plumb-line calibration of the same single-parameter model as radialWarp.
/// Points are measured in original (uncorrected) preview pixels, top left origin.
enum LensCalibration {
    static let limits = -1.0/3...1.0/3 // Existing monotone Metal warp domain.

    // Invert the shader on its visible domain. Bisection ends at machine precision.
    static func corrected(_ p: CGPoint, size: CGSize, k: Double) -> CGPoint? {
        let c = CGPoint(x: size.width/2, y: size.height/2)
        let x = p.x-c.x, y = p.y-c.y
        let r = hypot(x,y)/hypot(c.x,c.y)
        if r == 0 || k == 0 { return p }
        let target = r * max(1,1+k)
        guard target <= 1+k else { return nil }
        var lo = 0.0, hi = 1.0
        while lo.nextUp < hi {
            let mid = (lo+hi)/2
            if mid*(1+k*mid*mid) < target { lo = mid } else { hi = mid }
        }
        return CGPoint(x: c.x+x*hi/r, y: c.y+y*hi/r)
    }

    static func fit(_ points: [CGPoint], size: CGSize) throws -> Double {
        // Three points constrain a line's angle, offset and one radial coefficient.
        let bounds = CGRect(origin: .zero, size: size)
        guard size.width > 0, size.height > 0, points.count == 3, points.allSatisfy(bounds.contains) else {
            throw PocketError("Received \(points.count) points. Mark exactly three points inside the original frame.")
        }
        let a = points[0], b = points[1], c = points[2]
        let dx = c.x-a.x, dy = c.y-a.y
        let along = (b.x-a.x)*dx + (b.y-a.y)*dy
        guard along > 0, along < dx*dx+dy*dy,
              abs((bounds.midX-a.x)*dy - (bounds.midY-a.y)*dx) > hypot(dx,dy) else {
            throw PocketError("Mark the ends and middle in order on a long edge away from the image center.")
        }
        func residual(_ k: Double) throws -> Double {
            let p = points.compactMap { corrected($0, size: size, k: k) }
            guard p.count == points.count else { throw PocketError("Move the end points away from the corners.") }
            return (p[1].x-p[0].x)*(p[2].y-p[0].y) - (p[1].y-p[0].y)*(p[2].x-p[0].x)
        }
        if try residual(0) == 0 { return 0 }
        // Negative k crops the corners. Only fit coefficients which keep all
        // three points inside the shader's unit disk.
        let radius = hypot(bounds.midX,bounds.midY)
        let outer = points.map { hypot($0.x-bounds.midX,$0.y-bounds.midY) / radius }.max()!
        var lo = max(limits.lowerBound, (outer-1).nextUp), hi = limits.upperBound
        let left = try residual(lo), right = try residual(hi)
        guard left.sign != right.sign || left == 0 || right == 0 else {
            throw PocketError("No straight-line fit in −⅓…+⅓. Re-mark the same edge, avoiding the corners.")
        }
        if left == 0 { return lo }
        if right == 0 { return hi }
        while lo.nextUp < hi {
            let mid = (lo+hi)/2
            let value = try residual(mid)
            if value == 0 { return mid }
            if value.sign == left.sign { lo = mid } else { hi = mid }
        }
        return hi
    }

    static func measure(_ original: CIImage, context: CIContext) throws -> [CGPoint] {
        let w = Int(original.extent.width), h = Int(original.extent.height)
        var bytes = [UInt8](repeating: 0, count: w*h)
        context.render(original.oriented(.downMirrored), toBitmap: &bytes, rowBytes: w,
            bounds: original.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
        return try chart(bytes,width:w,height:h)
    }

    /// A black/white horizontal boundary filling the frame, away from center.
    /// Use the middle half to avoid corners cropped by the correction.
    static func chart(_ bytes: [UInt8], width: Int, height: Int) throws -> [CGPoint] {
        let issue = PocketError("Fill the frame with a single horizontal black/white edge above or below center, or mark three points manually.")
        guard width >= 4, height >= 2, bytes.count == width*height else { throw issue }
        var edge = [CGPoint]()
        let mid = Double(UInt8.max)/2
        for x in width/4...width*3/4 {
            var crossing: Double?
            for y in 1..<height {
                let a = Double(bytes[(y-1)*width+x]), b = Double(bytes[y*width+x])
                if (a < mid) != (b < mid) {
                    guard crossing == nil else { throw issue }
                    crossing = Double(y)-0.5+(mid-a)/(b-a)
                }
            }
            guard let crossing else { throw issue }
            edge.append(CGPoint(x: Double(x)+0.5,y: crossing))
        }
        let samples = [edge[0], edge[edge.count/2], edge[edge.count-1]]
        let size = CGSize(width: width,height: height)
        let k = try fit(samples, size: size)
        guard let a = corrected(samples[0],size:size,k:k), let b = corrected(samples[2],size:size,k:k) else { throw issue }
        let dx = b.x-a.x, dy = b.y-a.y
        // With a pixel-quantized edge, endpoint and interior errors can
        // each contribute half a pixel of perpendicular deviation.
        for point in edge {
            guard let p = corrected(point,size:size,k:k),
                  abs((p.x-a.x)*dy-(p.y-a.y)*dx) <= hypot(dx,dy) else { throw issue }
        }
        return samples
    }
}

extension Studio {
    var calibrationKey: String? {
        let description: String
        if live, let id = rig.book?.identity, let zoom = rig.pose?.zoom {
            description = "usb/\(id)/\(resolution.rawValue)/\(zoom)"
        } else if !live, let name = receiver.wifiName, let format = receiver.videoFormat,
                  let zoom = receiver.wirelessZoom, receiver.previewSize != nil {
            description = "wifi/\(name)/\(format.name)/\(Int((zoom*PocketLens.unit).rounded()))"
        } else { return nil }
        return "lens." + SHA256.hash(data: Data(description.utf8)).map { String(format:"%02x",$0) }.joined()
    }

    var savedCorrection: Double? {
        guard let key = calibrationKey, let k = UserDefaults.standard.object(forKey: key) as? Double,
              LensCalibration.limits.contains(k) else { return nil }
        return k
    }

    func applyCalibration(_ k: Double, save: Bool) throws {
        guard !locked, !receiver.cardBusy, !sharing, !sharePending, autoFrameTask == nil, !wirelessScenes.busy,
              media.pipeline.warp != nil, LensCalibration.limits.contains(k) else {
            throw PocketError("Stop recording, sharing and motion before calibrating. A Metal warp and a value in −⅓…+⅓ are required.")
        }
        if save {
            guard let key = calibrationKey else { throw PocketError("Wait for a camera ID, format and zoom before saving.") }
            UserDefaults.standard.set(k,forKey:key)
        }
        look.compareOriginal = false
        look.radial = k
    }
}

struct LensControls: View {
    @ObservedObject var studio: Studio
    @ObservedObject var rig: Rig
    @ObservedObject var receiver: StatusReceiver
    @State private var frozen: CIImage?
    @State private var key: String?
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Button("Calibrate…") {
                    guard let image = studio.media.pipeline.freshOriginal(for: studio.live ? .usb : .wifi) else {
                        note = "Wait for a live preview."; return
                    }
                    key = studio.calibrationKey; frozen = image; note = ""
                }
                if let k = studio.savedCorrection {
                    Button("Use saved") {
                        do { try studio.applyCalibration(k, save: false); note = "" }
                        catch { note = error.localizedDescription }
                    }
                }
            }.disabled(studio.locked || studio.sharing || receiver.cardBusy || studio.autoFrameTask != nil)
            if !note.isEmpty { Text(note).font(.caption) }
        }.sheet(isPresented: Binding(get: { frozen != nil },set: { if !$0 { frozen = nil } })) {
            if let frozen { CalibrationSheet(studio: studio, original: frozen, key: key) }
        }
    }
}

private struct CalibrationSheet: View {
    @ObservedObject var studio: Studio
    let original: CIImage
    let key: String?
    @Environment(\.dismiss) private var dismiss
    @State private var points = [CGPoint]()
    @State private var value: Double?
    @State private var error = ""
    @State private var compare = false

    private func solve(_ input: [CGPoint]) {
        points = input; error = ""
        guard points.count == 3 else { return }
        do { value = try LensCalibration.fit(points, size: original.extent.size) }
        catch { self.error = error.localizedDescription }
    }

    private func automatic() {
        do { solve(try LensCalibration.measure(original, context: studio.media.pipeline.context)) }
        catch { self.error = error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioLayout.padding) {
            Text("Calibrate lens").font(.title2.bold())
            Text("Mark a long straight edge away from the center. Click one end, the middle, then the other end. For Auto, use a single black and white horizontal boundary across the frame.")
            let size = original.extent.size
            let image = Look(radial: compare ? 0 : value ?? 0).apply(original, warp: studio.media.pipeline.warp)
            if let cg = studio.media.pipeline.context.createCGImage(image,from:original.extent) {
                Image(decorative: cg, scale: 1).resizable().aspectRatio(contentMode:.fit)
                    .overlay {
                        GeometryReader { proxy in
                            if value == nil || compare {
                                ForEach(points.indices,id: \.self) { i in
                                    Circle().stroke(StudioLayout.accent,lineWidth:2).frame(width:StudioLayout.padding,height:StudioLayout.padding)
                                        .position(x: points[i].x*proxy.size.width/size.width,y: points[i].y*proxy.size.height/size.height)
                                }
                            } else { Guides(thirds:true,center:true,portrait:false) }
                            Color.clear.contentShape(Rectangle()).onTapGesture { p in
                                guard points.count < 3 else { return }
                                solve(points + [CGPoint(x:p.x*size.width/proxy.size.width,y:p.y*size.height/proxy.size.height)])
                            }
                        }
                    }
                    .frame(maxWidth:.infinity,maxHeight:StudioLayout.unit * 18)
            }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Button("Auto", action: automatic).disabled(value != nil)
                Button("Reset") { points = []; value = nil; error = ""; compare = false }
                if let value {
                    Toggle("Original", isOn:$compare)
                    Text(value.formatted(.number.precision(.fractionLength(4)))).monospacedDigit()
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(key == nil ? "Apply" : "Save & apply") {
                    guard let value else { return }
                    guard key == studio.calibrationKey else { error = "Source or zoom changed. Reopen calibration."; return }
                    do { try studio.applyCalibration(value,save:key != nil); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.disabled(value == nil).keyboardShortcut(.defaultAction)
            }
        }.padding().frame(width:StudioLayout.inspector * 2).buttonStyle(.automatic)
    }
}
