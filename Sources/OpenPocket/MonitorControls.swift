import SwiftUI
import PocketKit

// The monitor's controls live above the Metal surface, outside the capture path.
// Use the native control height and the same spacing as the inspector.
extension View {
    // Put the hit area inside the button label. A frame outside a plain
    // SwiftUI button still leaves only the glyph clickable.
    func monitorTarget() -> some View {
        frame(minWidth: StudioLayout.unit, minHeight: StudioLayout.unit)
            .contentShape(Rectangle())
    }

    func monitorPill() -> some View {
        self.font(.callout.weight(.medium))
            .padding(.horizontal, StudioLayout.padding)
            .frame(minHeight: StudioLayout.unit + StudioLayout.padding)
            .background(.regularMaterial, in: Capsule())
            .overlay { Capsule().strokeBorder(.quaternary).allowsHitTesting(false) }
    }
}

struct MonitorControls: View {
    @ObservedObject var studio: Studio
    @ObservedObject var rig: Rig
    let showStick: Bool
    let openScenes: () -> Void
    @State private var microphone = false
    @State private var adjustments = false
    @State private var profiles = false
    @State private var control = false
    private let unit = StudioLayout.unit

    var body: some View {
        GeometryReader { proxy in
            // Leave one button gap between the scene list and the 6-unit stick.
            let stick = showStick && !rig.cameraControl && proxy.size.height >= unit * 12 && rig.inRange
            VStack(alignment: .leading, spacing: StudioLayout.padding) {
                microphoneStrip
                Button { studio.histogram.toggle() } label: {
                    Label("Histogram", systemImage: "chart.bar.xaxis")
                        .foregroundStyle(studio.histogram ? StudioLayout.accent : .primary).monitorPill()
                }
                // Four pills plus padding and the plot need more height than a compact monitor.
                .popover(isPresented: Binding(get: { studio.histogram && proxy.size.height < unit * 14 },
                                               set: { studio.histogram = $0 })) {
                    HistogramMonitor(pipeline: studio.media.pipeline).padding().preferredColorScheme(.dark)
                }
                if studio.histogram && proxy.size.height >= unit * 14 {
                    HistogramMonitor(pipeline: studio.media.pipeline)
                        .padding(StudioLayout.padding / 2)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: StudioLayout.padding))
                }
                Spacer(minLength: 0)
                HStack(spacing: StudioLayout.padding) {
                    Button { profiles.toggle() } label: {
                        HStack {
                            Image(systemName: "camera.filters")
                            Text(studio.profileName == FilmStyle.original.rawValue ? "LUTs" : studio.profileName)
                                .lineLimit(1).truncationMode(.middle)
                        }.frame(maxWidth: StudioLayout.tile, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(studio.look.compareOriginal ? .secondary : .primary).monitorPill()
                    }.accessibilityLabel("Looks and LUTs").accessibilityValue(studio.profileName)
                        .popover(isPresented: $profiles, arrowEdge: .top) {
                            ScrollView { ProfilePicker(studio: studio).padding(StudioLayout.padding) }
                                .buttonStyle(.automatic).frame(width: StudioLayout.inspector, height: StudioLayout.tile * 4)
                                .preferredColorScheme(.dark)
                        }
                    Button { adjustments.toggle() } label: {
                        Label("Adjust", systemImage: "slider.horizontal.3").monitorPill()
                    }.popover(isPresented: $adjustments, arrowEdge: .top) {
                        LookPanel(studio: studio, includeProfiles: false).buttonStyle(.automatic)
                            .frame(width: StudioLayout.inspector, height: StudioLayout.tile * 4)
                            .preferredColorScheme(.dark)
                    }
                }
                if !rig.cameraControl, let pose = rig.pose, let limits = rig.limits {
                    HStack(spacing: StudioLayout.padding) {
                        Button { rig.zoom(-1) } label: {
                            Image(systemName: "minus").monitorTarget()
                        }.accessibilityLabel("Zoom out").disabled(pose.zoom <= limits.min.zoom)
                        Button(action: rig.resetZoom) {
                            Text("Zoom \(pose.zoom)").monospacedDigit().monitorTarget()
                        }.help("Raw camera zoom · Click to reset")
                        Button { rig.zoom(1) } label: {
                            Image(systemName: "plus").monitorTarget()
                        }.accessibilityLabel("Zoom in").disabled(pose.zoom >= limits.max.zoom)
                    }.monitorPill()
                }
            }.padding(StudioLayout.padding)
            VStack(alignment: .trailing, spacing: StudioLayout.padding) {
                sceneRail
                Spacer(minLength: 0)
                if stick {
                    Joystick(rig: rig).onDisappear { rig.stopJog() }
                }
                TrackingAction(studio: studio, receiver: studio.receiver, showSettings: { control = true })
                Button { control.toggle() } label: {
                    Label(rig.cameraControl ? "Pocket" : "Manual", systemImage: rig.cameraControl ? "lock.fill" : "hand.draw")
                        .foregroundStyle(rig.cameraControl ? StudioLayout.accent : .primary).monitorPill()
                }.popover(isPresented: $control, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: StudioLayout.padding) {
                        Text("Gimbal control").font(.headline)
                        Picker("Gimbal control", selection: Binding(get: { rig.cameraControl }, set: studio.setCameraControl)) {
                            Text("Manual").tag(false)
                            Text("Pocket").tag(true)
                        }.pickerStyle(.segmented).labelsHidden()
                        Text(rig.cameraControl
                            ? "Mac movement and recall are blocked. Drag a box around a subject when Wi-Fi is connected."
                            : "Grab the picture to reframe. Selecting a target hands control to the Pocket.")
                        Divider()
                        WiFiControls(receiver: studio.receiver)
                        Divider()
                        Text("Bluetooth · Experimental").font(.headline)
                        WirelessControls(receiver: studio.receiver)
                        Text("The green box comes from DJI. With Bluetooth alone, double-tap the subject on the Pocket screen.")
                            .foregroundStyle(.secondary).font(.caption)
                    }.padding().frame(width: StudioLayout.inspector).buttonStyle(.automatic).preferredColorScheme(.dark)
                }.help("Gimbal control and camera connections  ⌘T")
            }.padding(StudioLayout.padding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }.buttonStyle(.plain)
    }

    private var microphoneStrip: some View {
        HStack(spacing: StudioLayout.padding) {
            Button { microphone.toggle() } label: {
                HStack {
                    Image(systemName: studio.listening ? "headphones" : "mic.fill")
                    Text(studio.micID == PocketAudio.route ? studio.pocketMix.rawValue : studio.inputName)
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: StudioLayout.tile + unit * 2, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.down").font(.caption)
                }.monitorTarget()
            }.accessibilityLabel("Microphone settings")
                .accessibilityValue(studio.micID == PocketAudio.route ? studio.inputName + " · " + studio.pocketMix.rawValue : studio.inputName)
                .help("Choose input and control the Mac mix")
                .popover(isPresented: $microphone, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: StudioLayout.padding) {
                        Text("Microphone").font(.headline)
                        MicrophoneControls(studio: studio)
                    }.padding().frame(width: StudioLayout.inspector + unit).buttonStyle(.automatic)
                        .preferredColorScheme(.dark)
                }
            if !studio.micID.isEmpty {
                InputMeter(meter: studio.meter).frame(width: StudioLayout.tile).lineLimit(1)
                Button { studio.mix.muted.toggle() } label: {
                    Image(systemName: studio.mix.scale == 0 ? "mic.slash.fill" : "mic").monitorTarget()
                        .foregroundStyle(studio.mix.scale == 0 ? Color.red : .primary)
                }.accessibilityLabel(studio.mix.muted ? "Unmute Mac recording" : "Mute Mac recording")
                    .help("Mute the Mac mix only")
            }
        }.monitorPill()
    }

    private var sceneRail: some View {
        VStack(spacing: StudioLayout.padding / 2) {
            Button(action: openScenes) {
                Text("Scenes").font(.caption.weight(.semibold)).monitorTarget()
            }.help("Open thumbnails and scene options")
            Button(action: studio.newScene) {
                Image(systemName: "plus").monitorTarget()
            }.accessibilityLabel("Save scene")
                .disabled(!rig.readyToSave).help("Save scene  ⌘S")
            if let shots = rig.book?.shots, !shots.isEmpty {
                // Only the nine single-digit shortcuts go on the monitor.
                let visible = Array(shots.prefix(9))
                ScrollView(.vertical) {
                    VStack(spacing: StudioLayout.padding / 2) {
                        ForEach(Array(visible.enumerated()), id: \.element.id) { index, shot in
                            let current = rig.pose.map { rig.limits?.near($0, shot.pose) == true } ?? false
                            Button { rig.recall(shot) } label: {
                                Text("\(index + 1)").font(.body.monospacedDigit().weight(.medium))
                                    .frame(width: unit + StudioLayout.padding / 2, height: unit + StudioLayout.padding / 2)
                                    .foregroundStyle(current ? Color.black : .primary)
                                    .background(current ? StudioLayout.accent : Color.secondary.opacity(0.2), in: Circle())
                            }.disabled(rig.cameraControl).accessibilityLabel("Scene \(index+1) · \(shot.name)")
                                .accessibilityValue(current ? "Current scene" : "")
                                .help("\(shot.name)  ⌥\(index + 1)")
                        }
                    }
                }.frame(width: unit + StudioLayout.padding)
                    .frame(maxHeight: CGFloat(visible.count) * (unit + StudioLayout.padding))
            }
        }.padding(StudioLayout.padding / 2).background(.regularMaterial, in: RoundedRectangle(cornerRadius: StudioLayout.padding))
    }
}

struct HistogramMonitor: View {
    let pipeline: ImagePipeline
    var body: some View {
        VStack(spacing: 0) {
            Viewfinder(zoom: { _ in }, inspect: nil, pipeline: pipeline, histogram: true)
                .frame(width: CGFloat(Int(UInt8.max) + 1), height: ImagePipeline.histogramHeight).allowsHitTesting(false)
            HStack {
                Text("Shadows")
                Spacer()
                Text("Midtones")
                Spacer()
                Text("Highlights")
            }.font(.caption).frame(width: CGFloat(Int(UInt8.max) + 1))
        }.accessibilityElement(children: .combine).accessibilityLabel("Live RGB histogram")
            .help("Left is dark, right is bright. The tallest color peak fills the graph. Use Clipping warnings to see lost detail.")
    }
}

struct WiFiControls: View {
    @ObservedObject var receiver: StatusReceiver
    var body: some View {
        VStack(alignment: .leading, spacing: StudioLayout.padding / 2) {
            Text("Pocket Wi-Fi").font(.headline)
            if let name = receiver.wifiName {
                Label(name, systemImage: "wifi")
                if let mode = receiver.wifiExposure { Text("Exposure at connection · " + mode).font(.caption) }
                HStack {
                    Button("Check tracking", action: receiver.readTracking)
                    Button("Stop tracking") {
                        do { try receiver.requestTarget(nil) }
                        catch { receiver.message = error.localizedDescription }
                    }
                }
            } else {
                Text("Select a camera below to join its Wi-Fi, or connect on a network you already joined. Use Video mode for SD recording.")
            }
            if !receiver.wifiMessage.isEmpty { Text(receiver.wifiMessage).font(.callout) }
            if receiver.wifiActive {
                Button("Disconnect Wi-Fi control", action: receiver.disconnectWiFi).disabled(receiver.cardBusy)
                    .help("Ends the control session only. Stop tracking separately.")
            } else {
                if let target = receiver.selectedName ?? receiver.remembered, target.lowercased().hasPrefix("osmopocket3-") {
                    Button("Join " + target) { receiver.joinWiFi(target) }
                }
                Button("Connect Wi-Fi control", action: receiver.connectWiFi)
            }
            if (receiver.wifiConnected && receiver.hasUSB) || receiver.autoJoin {
                Toggle("Auto-join with USB", isOn: Binding(get: { receiver.autoJoin }, set: receiver.rememberWiFi))
                    .help("Switch Mac Wi-Fi to this Pocket at launch or USB reconnect. This can interrupt internet access.")
            }
        }
    }
}

private struct TrackingAction: View {
    let studio: Studio
    @ObservedObject var receiver: StatusReceiver
    let showSettings: () -> Void
    var body: some View {
        let locked = receiver.trackingLabel == "locked"
        let available = receiver.wifiConnected
        let title = !available ? "Tracking" : locked || receiver.requestingTarget ? "Stop tracking" : "Track center"
        Button {
            guard available else { showSettings(); return }
            do { try studio.selectTarget(locked || receiver.requestingTarget ? nil : ControlInput.centerTarget) }
            catch { studio.error = error.localizedDescription }
        } label: {
            Label(title, systemImage: locked ? "stop.circle" : StudioLayout.frameFacesSymbol)
                .foregroundStyle(locked ? Color.green : .primary).monitorPill()
        }.help(available ? "Acquire the center subject or stop tracking. The gimbal can move." : "Connect Wi-Fi to request DJI tracking.")
    }
}
