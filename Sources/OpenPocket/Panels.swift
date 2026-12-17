import SwiftUI
import PocketKit
import CoreImage
import AVFoundation

struct LookPanel: View {
    @ObservedObject var studio: Studio
    var includeProfiles = true
    @State private var histogram = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioLayout.padding) {
                if includeProfiles {
                    ProfilePicker(studio: studio)
                    Divider()
                }
                Text("Monitor").font(.headline)
                Toggle("Focus peaking", isOn: $studio.peaking)
                    .help("Highlights high-contrast edges in green on the monitor. Click the preview to magnify.")
                Toggle("Clipping warnings", isOn: $studio.clipping)
                    .disabled(studio.media.pipeline.clipping == nil)
                    .help("Monitor only. Red marks clipped highlights, blue marks black.")
                Toggle("Histogram on preview", isOn: $studio.histogram)
                DisclosureGroup("RGB histogram", isExpanded: $histogram) {
                    if histogram && (studio.live || studio.receiver.previewSize != nil) {
                        HistogramMonitor(pipeline: studio.media.pipeline)
                        Text("Each peak counts pixels at that brightness. A spike against either edge can mean lost detail.").font(.caption)
                    }
                }.disabled(!studio.live && studio.receiver.previewSize == nil)
                Divider()
                if studio.live {
                    PocketSettings(receiver: studio.receiver, info: studio.readings, fps: studio.fps)
                    Divider()
                }
                HStack {
                    Text("Mac adjustments").font(.headline)
                    Spacer()
                    Button("Reset") { studio.look.resetAdjustments() }.help("Reset Mac adjustments only")
                }
                Text(!studio.live ? "Monitor only. These effects do not change the SD recording." : studio.look.bake ? "Applied to preview and Mac recording." : "Preview only. Enable Apply look to recording to include these effects in the Mac file.")
                    .font(.caption).foregroundStyle(.secondary)
                // Pocket 3 manual WB endpoints documented by OpenPocketCine.
                adjust("Temperature correction (K)", $studio.look.temperature, 2000...10000)
                control("Exposure correction (EV)", $studio.look.exposure, "CIExposureAdjust", kCIInputEVKey)
                control("Contrast", $studio.look.contrast, "CIColorControls", kCIInputContrastKey)
                control("Saturation", $studio.look.saturation, "CIColorControls", kCIInputSaturationKey)
                control("Highlights", $studio.look.highlights, "CIHighlightShadowAdjust", "inputHighlightAmount")
                control("Shadows", $studio.look.shadows, "CIHighlightShadowAdjust", "inputShadowAmount")
                control("Vibrance", $studio.look.vibrance, "CIVibrance", kCIInputAmountKey)
                if studio.media.pipeline.warp != nil {
                    Divider()
                    Text("Lens").font(.headline)
                    // For r -> r + kr³ the derivative stays nonnegative on [0,1] if k >= -1/3.
                    adjust("Radial correction", $studio.look.radial, LensCalibration.limits)
                    LensControls(studio: studio, rig: studio.rig, receiver: studio.receiver)
                }
                Text("Preview rotation and mirroring never change the recorded file.").font(.caption).foregroundStyle(.secondary)
            }.padding(StudioLayout.padding).toggleStyle(.switch).controlSize(.small)
        }
    }
    @ViewBuilder private func control(_ title: String, _ binding: Binding<Double>, _ filter: String, _ key: String) -> some View {
        if let range = Look.sliderRange(filter, key) {
            adjust(title, binding, range)
        }
    }
    private func adjust(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack {
            HStack { Text(title); Spacer(); Text(value.wrappedValue.formatted(.number.precision(.fractionLength(2)))).monospacedDigit() }
            Slider(value: value, in: range).accessibilityLabel(title)
        }
    }
}

struct CapturePanel: View {
    @ObservedObject var studio: Studio
    var body: some View {
        Form {
            Section {
                AutomationPanel(studio: studio)
            }
            Section("Local recording") {
                Picker("Format", selection: $studio.resolution) {
                    ForEach(Resolution.allCases, id: \.self) { Text($0.rawValue) }
                }.onChange(of: studio.resolution) { studio.configure() }
                Picker("Frame rate", selection: $studio.fps) {
                    ForEach(studio.resolution == .small ? [25,30] : [24,25,30], id: \.self) { Text("\($0) fps") }
                }.onChange(of: studio.fps) { studio.configure() }
                LabeledContent("Start delay") {
                    Text(studio.recordDelay == 0 ? "Off" : "\(studio.recordDelay) sec").monospacedDigit()
                    Stepper("Countdown seconds", value: $studio.recordDelay, in: 0...Int.max)
                        .labelsHidden()
                        .accessibilityValue("\(studio.recordDelay) seconds")
                        .help("The countdown starts when you press Record. Set zero for an immediate start.")
                }
                Picker("QuickTime codec", selection: $studio.codec) {
                    ForEach(MovieCodec.allCases, id: \.self) { Text($0.rawValue) }
                }
                if studio.codec == .proRes {
                    Text("Editing codec · large files. Webcam source quality stays the same.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let free = try? studio.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage {
                    LabeledContent("Available", value: ByteCountFormatter.string(fromByteCount: free, countStyle: .file))
                }
                Button("Change folder…", action: studio.chooseFolder)
                Button(studio.folder.path) { NSWorkspace.shared.open(studio.folder) }
                    .buttonStyle(.link).lineLimit(2).truncationMode(.middle)
                    .disabled(!FileManager.default.fileExists(atPath: studio.folder.path))
            }.disabled(studio.locked)
            Section("Hands-free · experimental") {
                Toggle("Mac hand gestures", isOn: Binding(get: { studio.look.gestures }, set: studio.enableGestures))
                    .disabled(!studio.live)
                Text("Hold two fingers up for one second to start. Hold an open hand to stop. Lower your hand between cues.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Audio") {
                MicrophoneControls(studio: studio)
            }
            Button("Reconnect camera") { studio.configure() }.disabled(studio.locked)
            ExtensionSection(studio: studio, installer: studio.installer)
            DisclosureGroup("Cards & Bluetooth") {
                AccessorySections(card: studio.card, receiver: studio.receiver)
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
    }
}

struct ExtensionSection: View {
    @ObservedObject var studio: Studio
    @ObservedObject var installer: ExtensionInstaller
    var body: some View {
        Section("Virtual camera") {
            Picker("Output", selection: $studio.destination) {
                ForEach(CameraDestination.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.disabled(studio.sharing || studio.sharePending)
            if studio.destination == .openPocket && installer.identifier != nil {
                Button("Activate extension…") { installer.activate() }.disabled(studio.sharing)
                if !installer.note.isEmpty { Text(installer.note).font(.caption) }
            }
            if !studio.sharing {
                Text(studio.destination.setup).font(.caption).foregroundStyle(.secondary)
            }
            Button(studio.sharing ? "Stop sharing" : "Share preview", systemImage: studio.sharing ? "video.slash" : "video",
                   action: studio.toggleSharing).disabled(studio.sharePending)
            Text("Select \(studio.destination.rawValue) in your video app. Shares the processed preview at 1080p without controls or audio.").font(.caption)
        }
    }
}

struct MicrophoneControls: View {
    @ObservedObject var studio: Studio
    var body: some View {
        Picker("Input", selection: Binding(get: { studio.micID }, set: studio.selectMic)) {
            Text("Video only").tag("")
            if !studio.micID.isEmpty && studio.selectedMic == nil { Text("Input missing").tag(studio.micID) }
            ForEach(studio.mics, id: \.uniqueID) { mic in Text(PocketAudio.name(mic)).tag(PocketAudio.id(mic)) }
        }.disabled(studio.locked)
        Toggle("Auto-switch DJI receivers", isOn: Binding(get: { studio.autoMic }, set: studio.automaticMic))
            .disabled(studio.locked)
            .help("Prefer one DJI Mic receiver on this Mac. Fall back to the Pocket when a selected mic is missing. Video only stays off. Changes wait until the take ends.")
        if studio.micID == PocketAudio.route {
            Text(studio.pocketMix.rawValue).font(.headline)
            Text("Source estimated from the two USB channels.")
                .font(.caption).foregroundStyle(.secondary)
        } else if studio.mics.contains(where: { $0.modelID == PocketAudio.model }) {
            Button("Use Pocket audio") { studio.selectMic(PocketAudio.route) }.disabled(studio.locked)
        }
        PocketAudioControls(receiver: studio.receiver)
        if !studio.micID.isEmpty {
            InputMeter(meter: studio.meter, detailed: true)
            Toggle("Mute Mac recording", isOn: $studio.mix.muted)
            HStack {
                Slider(value: $studio.mix.level, in: 0...1) { Text("Level") }
                Text(studio.mix.level, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }.disabled(studio.mix.muted)
            Toggle("Monitor audio", isOn: $studio.listening).disabled(studio.selectedMic == nil)
            Text("Meters show input before mute and level. These controls affect the Mac recording and headphones only.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct PocketSettings: View {
    @ObservedObject var receiver: StatusReceiver
    let info: CameraReadings?
    let fps: Int
    @State private var draftKelvin: Int?
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: StudioLayout.padding) {
            HStack {
                Label("On the Pocket", systemImage: "camera").font(.headline)
                Spacer()
                if receiver.wifiConnected {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        draftKelvin = nil
                        error = ""
                        receiver.refreshSettings()
                    }.disabled(receiver.changingSetting)
                }
            }
            if receiver.wifiConnected {
                Text(receiver.wifiName ?? "").font(.caption).foregroundStyle(.secondary)
                if let mode = receiver.focusMode {
                    Picker("Autofocus", selection: Binding(get: { mode }, set: { change(.focusMode($0)) })) {
                        ForEach(PocketFocusMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).disabled(!receiver.focusModeReady)
                    .help("AF-S focuses once. AF-C adjusts continuously. Stop tracking before switching.")
                }
                if let color = receiver.color, receiver.videoStatus?.isVideo == true {
                    Picker("Colour", selection: Binding(get: { color }, set: { change(.color($0)) })) {
                        ForEach(PocketColor.allCases, id: \.self) { Text($0.label).tag($0) }
                    }.disabled(receiver.cardBusy || receiver.changingSetting)
                }
                if let mode = receiver.exposureMode {
                    Picker("Exposure", selection: Binding(get: { mode == "Manual" },
                           set: { change(.manualExposure($0)) })) {
                        Text("Auto").tag(false)
                        Text("Manual").tag(true)
                    }.pickerStyle(.segmented).disabled(receiver.changingSetting)
                }
                if let reading = receiver.wifiReading {
                    if receiver.exposureMode == "Manual" {
                        HStack {
                            Menu("ISO " + String(reading.iso)) {
                                ForEach(CameraSetting.sensitivities, id: \.self) { value in
                                    Button(String(value)) { change(.iso(value)) }
                                }
                            }.accessibilityLabel("Pocket ISO")
                            Menu(reading.shutterLabel) {
                                ForEach(CameraSetting.shutterSpeeds.filter { $0 >= fps }, id: \.self) { value in
                                    Button("1/\(value) s") { change(.shutter(value)) }
                                }
                            }.accessibilityLabel("Pocket shutter speed").disabled(fps == 0)
                        }.disabled(receiver.changingSetting)
                    } else {
                        HStack {
                            Text("ISO \(String(reading.iso))")
                            Spacer()
                            Text(reading.shutterLabel)
                        }.monospacedDigit()
                    }
                    if let thirds = reading.compensationThirds, receiver.exposureMode == "Automatic" {
                        Stepper(value: Binding(get: { thirds }, set: { change(.compensation(thirds: $0)) }),
                                in: CameraSetting.thirds) {
                            Text("Compensation  \(Double(thirds) / 3, format: .number.precision(.fractionLength(2))) EV")
                                .monospacedDigit()
                        }.disabled(receiver.changingSetting)
                    }
                } else { Text("No Wi-Fi exposure report yet.").font(.caption) }
                if let balance = receiver.balance {
                    balanceEditor(balance).disabled(receiver.changingSetting)
                } else { Text("No white balance reading. Try Refresh.").font(.caption) }
                if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.orange) }
                else if !receiver.settingMessage.isEmpty { Text(receiver.settingMessage).font(.caption) }
            } else {
                if let iso = info?.iso { LabeledContent("ISO", value: String(iso)) }
                if let shutter = info?.shutter { LabeledContent("Shutter", value: "\(shutter) s") }
                if let balance = info?.whiteBalance { LabeledContent("White balance", value: balance) }
                Text("For camera settings, join the Pocket’s Wi-Fi or use the gimbal menu to pair over Bluetooth. Keep USB connected.")
                    .font(.caption).foregroundStyle(.secondary)
                if receiver.wifiActive {
                    Button("Cancel connection", action: receiver.disconnectWiFi)
                } else { Button("Connect Wi-Fi control", action: receiver.connectWiFi) }
                if !receiver.wifiMessage.isEmpty { Text(receiver.wifiMessage).font(.caption) }
            }
            if let aperture = info?.aperture { LabeledContent("Aperture", value: "ƒ/\(aperture)") }
        }
        .onChange(of: receiver.wifiName) { _,_ in draftKelvin = nil; error = "" }
    }

    @ViewBuilder private func balanceEditor(_ balance: PocketWhiteBalance) -> some View {
        let k = draftKelvin ?? balance.manualKelvin
        LabeledContent("White balance", value: balance.automatic ? "Auto" : "\(balance.manualKelvin) K")
        HStack {
            Text(balance.automatic && draftKelvin == nil ? "Saved manual" : "Manual")
            Spacer()
            Text("\(String(k)) K").monospacedDigit()
        }.font(.caption)
        Slider(value: Binding(get: { Double(k) }, set: { draftKelvin = Int($0.rounded()) }),
               in: Double(CameraSetting.kelvin.lowerBound)...Double(CameraSetting.kelvin.upperBound),
               step: Double(CameraSetting.step)).accessibilityLabel("Pocket manual white balance")
        HStack {
            Button("Auto") { change(.automaticWhiteBalance) }.disabled(balance.automatic)
            Button("Apply \(String(k)) K") { change(.whiteBalance(kelvin: k)) }
                .disabled(!balance.automatic && balance.manualKelvin == k)
        }
    }

    private func change(_ setting: CameraSetting) {
        do {
            try receiver.apply(setting)
            switch setting {
            case .whiteBalance, .automaticWhiteBalance: draftKelvin = nil
            default: break
            }
            error = ""
        } catch { self.error = error.localizedDescription }
    }
}

struct PocketAudioControls: View {
    @ObservedObject var receiver: StatusReceiver
    @State private var issue = ""

    var body: some View {
        if receiver.wifiConnected {
            VStack(alignment: .leading) {
                Text("Pocket audio · Wi-Fi").font(.headline)
                if let channels = receiver.channels {
                    Picker("Channels", selection: Binding(get: { channels }, set: { change(.channels($0)) })) {
                        ForEach(PocketChannels.allCases, id: \.self) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented)
                }
                if let state = receiver.pocketMic {
                    Toggle("Mute Pocket mic", isOn: Binding(get: { state.muted }, set: { change(.micMuted($0)) }))
                    Stepper("Pocket gain  \(state.gain) dB", value: Binding(get: { state.gain },
                            set: { change(.micGain($0)) }), in: CameraSetting.gainRange)
                } else {
                    Text("No compatible wireless mic report.").font(.caption)
                }
                if !issue.isEmpty { Text(issue).foregroundStyle(.orange).font(.caption) }
                else if !receiver.settingMessage.isEmpty { Text(receiver.settingMessage).font(.caption) }
            }.disabled(receiver.changingSetting)
        }
    }

    private func change(_ setting: CameraSetting) {
        do { try receiver.apply(setting); issue = "" }
        catch { issue = error.localizedDescription }
    }
}
