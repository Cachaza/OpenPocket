import Accelerate
import AVFoundation
import SwiftUI

enum PocketAudio {
    static let model = "OsmoPocket3:2CA3:0023"
    // The logical route survives changes to the USB port. See MicRouting for temporary overrides.
    static let route = "openpocket.pocket3.audio"
    static func id(_ device: AVCaptureDevice) -> String {
        device.modelID == model ? route : device.uniqueID
    }
    static func name(_ device: AVCaptureDevice) -> String {
        device.modelID == model ? "Pocket 3 · USB audio" : device.localizedName
    }
}

struct AudioLevels: Equatable {
    let rate: Double
    let peaks: [Float]
    let frames: Int
    let identicalChannels: Bool?
    var hasSignal: Bool { peaks.contains { $0 > 0 } }

    // Native sample rate and channel count, normalized IEEE Float32 PCM for the
    // same peak measurement on captured samples and decoded test recordings.
    static let pcm: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: MemoryLayout<Float>.size * UInt8.bitWidth,
        AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false
    ]

    init?(_ sample: CMSampleBuffer) {
        guard let format = sample.formatDescription?.audioStreamBasicDescription,
              format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == MemoryLayout<Float>.size * UInt8.bitWidth,
              sample.numSamples > 0 else { return nil }
        rate = format.mSampleRate
        frames = sample.numSamples
        var identical: Bool?
        guard let values = try? sample.withAudioBufferList(body: { list, _ -> [Float]? in
            var values: [Float] = []
            for buffer in list {
                let stride = Int(buffer.mNumberChannels)
                guard let data = buffer.mData, stride > 0,
                      Int(buffer.mDataByteSize) >= sample.numSamples * stride * MemoryLayout<Float>.size else { return nil }
                if stride == 2 && list.count == 1 {
                    let p = data.assumingMemoryBound(to: Float.self)
                    identical = (0..<sample.numSamples).allSatisfy { p[$0 * 2] == p[$0 * 2 + 1] }
                }
                for index in 0..<stride {
                    var peak: Float = 0
                    vDSP_maxmgv(data.assumingMemoryBound(to: Float.self) + index, stride, &peak, vDSP_Length(sample.numSamples))
                    values.append(peak)
                }
            }
            return values
        }), values.count == format.mChannelsPerFrame, !values.isEmpty else { return nil }
        peaks = values
        identicalChannels = identical
    }
}

// Level changes invalidate only the meters, never the joystick or preview hierarchy.
final class AudioMeter: ObservableObject {
    @Published var levels: AudioLevels?
}

struct InputMeter: View {
    @ObservedObject var meter: AudioMeter
    var detailed = false
    var body: some View {
        if let levels = meter.levels {
            VStack(alignment: .leading, spacing: 0) {
                if detailed {
                    Text("\(levels.peaks.count) ch · \(Int(levels.rate)) Hz · Peak dBFS")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !levels.hasSignal {
                    Text(detailed ? "Digital silence. Unmute the Pocket first, then check the transmitter." : "No signal")
                        .foregroundStyle(.orange).font(.caption)
                }
                if levels.hasSignal || detailed {
                    ForEach(levels.peaks.indices, id: \.self) { i in
                        let peak = levels.peaks[i]
                        let label = levels.peaks.count == 2 ? ["L", "R"][i] : "\(i+1)"
                        let reading = peak > 0 ? String(format: "%.1f", 20 * log10(peak)) : "−∞"
                        HStack {
                            if detailed { Text(label) }
                            // Square-root taper makes quiet speech visible while full scale stays at 1.
                            ProgressView(value: min(1, sqrt(peak))).controlSize(.small)
                                .tint(peak >= 1 ? Color.red : StudioLayout.accent)
                                .accessibilityLabel("Channel " + label).accessibilityValue(reading + " dBFS")
                            if detailed { Text(reading).monospacedDigit().foregroundStyle(peak >= 1 ? Color.red : .primary) }
                        }.font(.caption)
                    }
                }
            }
        } else {
            Text("Waiting for audio…").font(.caption).foregroundStyle(.secondary)
        }
    }
}
