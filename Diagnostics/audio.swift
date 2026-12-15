import AVFoundation
import Accelerate
import CoreAudio

func fail(_ message: String) -> Never { print(message); exit(1) }

// Read only the Pocket USB input. Never record the default microphone as a fallback.
// Compare the native Core Audio route with the app's AVFoundation movie.
let inputs = AVCaptureDevice.DiscoverySession(deviceTypes: [.external, .microphone],
                                              mediaType: .audio, position: .unspecified).devices
    .filter { $0.modelID == "OsmoPocket3:2CA3:0023" }
guard inputs.count == 1, let pocket = inputs.first else { fail("Connect exactly one Pocket 3 in Webcam mode.") }
guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { fail("Allow microphone access first.") }
var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                         mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
var uid: CFString = pocket.uniqueID as CFString
var device = AudioDeviceID(kAudioObjectUnknown)
var size = UInt32(MemoryLayout.size(ofValue: device))
let status = withUnsafePointer(to: &uid) {
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size),
                               $0, &size, &device)
}
guard status == noErr, device != kAudioObjectUnknown else { fail("Could not resolve Pocket audio device.") }
address.mSelector = kAudioDevicePropertyStreamFormat
address.mScope = kAudioObjectPropertyScopeInput
var format = AudioStreamBasicDescription()
size = UInt32(MemoryLayout.size(ofValue: format))
guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &format) == noErr,
      format.mChannelsPerFrame == 2, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
      format.mBitsPerChannel == MemoryLayout<Float>.size * UInt8.bitWidth else {
    fail("Expected the Pocket stereo Float32 mix, received \(format). Check Audio MIDI Setup.")
}
// Query the main input and each channel. No writes or system-default changes.
for element in 0...format.mChannelsPerFrame {
    for (label, selector) in [("mute", kAudioDevicePropertyMute), ("volume", kAudioDevicePropertyVolumeScalar),
                              ("source", kAudioDevicePropertyDataSource)] {
        var property = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeInput, mElement: element)
        guard AudioObjectHasProperty(device, &property) else { print("Input",element,label,"unavailable"); continue }
        var writable = DarwinBoolean(false)
        var value: UInt32 = 0
        var length = UInt32(MemoryLayout.size(ofValue: value))
        let result = AudioObjectGetPropertyData(device, &property, 0, nil, &length, &value)
        let canWrite = AudioObjectIsPropertySettable(device, &property, &writable) == noErr && writable.boolValue
        let reading = selector == kAudioDevicePropertyVolumeScalar ? String(Float(bitPattern: value)) : String(value)
        print("Input",element,label,result == noErr ? reading : "unknown","writable",canWrite)
    }
}
var different = 0
let finished = DispatchSemaphore(value: 0)
var peaks = [Float](repeating: 0, count: Int(format.mChannelsPerFrame))
var count = 0
// Observe the same amount of audio as the media-only recording test.
let target = Int(format.mSampleRate * 2)
let queue = DispatchQueue(label: "org.openpocket.diagnostics.audio")
var proc: AudioDeviceIOProcID?
let created = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, buffers, _, _, _ in
    guard count < target else { return }
    let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffers))
    var left: (UnsafePointer<Float>, Int, Int)?
    var channel = 0
    var frames = 0
    for b in list {
        let stride = Int(b.mNumberChannels)
        guard stride > 0, let data = b.mData, channel + stride <= peaks.count else { return }
        frames = Int(b.mDataByteSize) / MemoryLayout<Float>.size / stride
        guard frames > 0 else { return }
        for i in 0..<stride {
            let samples = UnsafePointer(data.assumingMemoryBound(to: Float.self) + i)
            if let (prior, step, length) = left {
                guard length == frames else { return }
                for n in 0..<frames where prior[n * step] != samples[n * stride] { different += 1 }
            } else { left = (samples, stride, frames) }
            var peak: Float = 0
            vDSP_maxmgv(data.assumingMemoryBound(to: Float.self) + i, stride, &peak, vDSP_Length(frames))
            peaks[channel] = max(peaks[channel], peak)
            channel += 1
        }
    }
    guard channel == peaks.count else { return }
    count += frames
    if count >= target { finished.signal() }
}
guard created == noErr, let callback = proc else { fail("Could not open Pocket input (\(created)).") }
let started = AudioDeviceStart(device, callback)
guard started == noErr else { fail("Could not start Pocket input (\(started)).") }
let result = finished.wait(timeout: .now() + 20) // Same no-sample timeout as the video diagnostic.
AudioDeviceStop(device, callback)
AudioDeviceDestroyIOProcID(device, callback)
guard result == .success else { fail("No full sample window in 20 seconds. Check Pocket input.") }
print("Pocket 3 Core Audio", Int(format.mSampleRate), "Hz, samples/channel", count, "peaks", peaks, "unequal L/R pairs", different)
if peaks.allSatisfy({ $0 == 0 }) { fail("Digital silence on both channels. Check the Pocket volume bar, wireless link and mute.") }
