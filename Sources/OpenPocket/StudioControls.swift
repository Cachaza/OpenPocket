import SwiftUI
import PocketKit

enum Interaction: String, CaseIterable {
    case aim = "Aim", track = "Track", focus = "Focus"
    var symbol: String {
        switch self { case .aim: "hand.draw"; case .track: "viewfinder"; case .focus: "scope" }
    }
    var hint: String {
        switch self {
        case .aim: "Drag the image or use the arrow keys"
        case .track: "Draw a rectangle around your subject"
        case .focus: "Click to request camera focus"
        }
    }
}

struct WirelessControlsOverlay: View {
    @ObservedObject var studio: Studio
    @ObservedObject var receiver: StatusReceiver
    @ObservedObject var scenes: WirelessScenes
    @Binding var focus: Bool
    @State private var audio = false
    @State private var exposure = false
    @State private var zoom = false
    @State private var draft = 1.0
    private var mode: Interaction { studio.rig.cameraControl ? .track : focus ? .focus : .aim }
    var body: some View {
        VStack(spacing: StudioLayout.padding) {
            ViewThatFits(in: .horizontal) {
                HStack { mic; Spacer(); exposureButton(compact: false) }
                HStack { mic; Spacer(); exposureButton(compact: true) }
            }
            Spacer(minLength: 0)
            HStack(alignment: .center) {
                if let lens = receiver.lens {
                    Button { draft = lens.factor; zoom.toggle() } label: {
                        Text(lens.factor.formatted(.number.precision(.fractionLength(1...2))) + "×")
                            .monospacedDigit().monitorPill()
                    }.help("Pocket digital zoom").accessibilityLabel("Wireless zoom")
                    .disabled(receiver.trackingLabel != "idle" || scenes.busy)
                    .popover(isPresented: $zoom) {
                        VStack(alignment: .leading) {
                            Text("Zoom  " + draft.formatted(.number.precision(.fractionLength(2))) + "×").monospacedDigit()
                            Slider(value: $draft, in: lens.range) { Text("Digital zoom") } onEditingChanged: { editing in
                                if !editing { changeZoom(draft) }
                            }
                            HStack {
                                ForEach(Int(lens.range.lowerBound)...Int(lens.range.upperBound), id: \.self) { value in
                                    Button("\(value)×") { draft = Double(value); changeZoom(draft) }
                                }
                            }
                            Text(receiver.settingMessage).font(.caption).foregroundStyle(.secondary)
                        }.padding().frame(width: StudioLayout.inspector).buttonStyle(.automatic)
                            .disabled(receiver.changingSetting)
                    }
                }
                Spacer()
                if receiver.trackingLabel == "locked" || receiver.requestingTarget {
                    Button {
                        do { try studio.selectTarget(nil) } catch { studio.framingIssue = error.localizedDescription }
                    } label: { Label("Stop tracking", systemImage: "stop.circle.fill").monitorPill() }
                    .disabled(receiver.requestingTarget)
                } else {
                    HStack(spacing: 0) {
                        ForEach(Interaction.allCases, id: \.self) { item in
                            Button {
                                studio.setCameraControl(item == .track)
                                focus = item == .focus
                            } label: {
                                Label(item.rawValue, systemImage: item.symbol)
                                    .font(.callout.weight(.medium)).padding(.horizontal, StudioLayout.padding)
                                    .frame(height: StudioLayout.unit + StudioLayout.padding)
                                    .foregroundStyle(mode == item ? Color.black : Color.primary)
                                    .background(mode == item ? StudioLayout.accent : .clear, in: Capsule())
                                    .contentShape(Capsule())
                            }.help(item.hint).disabled(item == .focus && receiver.lens == nil)
                        }
                    }.background(.regularMaterial, in: Capsule()).disabled(scenes.busy)
                }
            }
        }.buttonStyle(.plain).padding(StudioLayout.padding)
    }

    private var mic: some View {
        Button { audio.toggle() } label: {
            HStack {
                Image(systemName: receiver.pocketMic?.muted == true ? "mic.slash.fill" : "mic.fill")
                if let mic = receiver.pocketMic { Text(mic.muted ? "Muted" : "\(mic.gain) dB").monospacedDigit() }
                if let value = receiver.wirelessMeter {
                    ProgressView(value: Double(value.level), total: Double(value.scale))
                        .frame(width: StudioLayout.tile * 3 / 4).tint(StudioLayout.accent)
                        .accessibilityLabel("Pocket audio indicator")
                }
                Image(systemName: "chevron.down").font(.caption)
            }.foregroundStyle(receiver.pocketMic?.muted == true ? Color.red : Color.primary).monitorPill()
        }.accessibilityLabel("Pocket audio").help("Camera level indicator. No audio playback over this link.")
        .popover(isPresented: $audio) {
            VStack(alignment: .leading) {
                PocketAudioControls(receiver: receiver).disabled(scenes.busy)
                Text("The camera sends a level indicator. Monitor sound on the Pocket.").font(.caption).foregroundStyle(.secondary)
            }.padding().frame(width: StudioLayout.inspector).buttonStyle(.automatic)
        }
    }

    private func exposureButton(compact: Bool) -> some View {
        Button { exposure.toggle() } label: {
            HStack(spacing: StudioLayout.padding) {
                if !compact, let r = receiver.wifiReading {
                    Text("ISO " + String(r.iso))
                    Text(r.shutterLabel)
                    if let ev = r.compensationThirds, receiver.exposureMode == "Automatic" {
                        Text(String(format: "%+.1f EV", Double(ev)/3))
                    }
                    if let wb = receiver.balance { Text(wb.automatic ? "AWB" : String(wb.manualKelvin) + " K") }
                } else { Text("Camera") }
                if let mode = receiver.focusMode { Text(mode.rawValue) }
                Image(systemName: "slider.horizontal.3")
            }.monospacedDigit().fixedSize().monitorPill()
        }.accessibilityLabel("Edit camera exposure, white balance and autofocus")
        .popover(isPresented: $exposure) {
            PocketSettings(receiver: receiver, info: nil, fps: receiver.videoFormat?.fps ?? 0)
                .padding().frame(width: StudioLayout.inspector).buttonStyle(.automatic).disabled(scenes.busy)
        }
    }

    private func changeZoom(_ value: Double) {
        do { try studio.changeLens(zoom: value) } catch { studio.framingIssue = error.localizedDescription }
    }
}
