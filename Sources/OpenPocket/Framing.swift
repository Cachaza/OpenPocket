import SwiftUI
import PocketKit

struct Framing: View {
    @ObservedObject var rig: Rig
    let live: Bool
    let horizontal: Bool
    @State private var confirmHome = false

    var body: some View {
        ScrollView {
            if rig.cameraControl {
                Label("Pocket controls the gimbal", systemImage: "lock.fill").foregroundStyle(StudioLayout.accent)
                Text("Connect Wi-Fi to select a target here, or double-tap on the Pocket. Stop tracking before switching to Manual with ⌘T.")
                    .font(.callout).padding(.horizontal, StudioLayout.padding)
            }
            let layout = horizontal
                ? AnyLayout(HStackLayout(alignment: .top, spacing: StudioLayout.unit))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: StudioLayout.padding))
            layout {
                VStack(spacing: StudioLayout.padding) {
                    HStack {
                        Text("Gimbal").font(.headline)
                        Spacer()
                        if rig.target != nil || rig.motion != nil {
                            Button("Stop", systemImage: "stop.fill", action: rig.stopAutomation)
                                .help("Cancel further commands  ⌘.")
                        } else {
                            Button("Home", systemImage: "scope") { confirmHome = true }
                                .disabled(rig.pose == nil || !live)
                        }
                    }
                    Joystick(rig: rig)
                        .frame(maxWidth: .infinity)
                        .disabled(!rig.inRange || !live)
                        .opacity(!rig.inRange || !live ? 0.45 : 1)
                }.frame(width: horizontal ? StudioLayout.unit * 8 : nil)
                if let p = rig.pose, let book = rig.book {
                    VStack(alignment: .leading, spacing: StudioLayout.padding) {
                        if rig.inRange {
                            axis("Pan", \.pan, p, book.limits)
                            axis("Tilt", \.tilt, p, book.limits)
                        } else {
                            let l = book.limits
                            Text("Pan \(p.pan) [\(l.min.pan)…\(l.max.pan)] · Tilt \(p.tilt) [\(l.min.tilt)…\(l.max.tilt)] arcsec. Reframe on the Pocket or choose Home to enable aiming and saving.")
                                .font(.callout).foregroundStyle(.orange)
                        }
                        if (book.limits.min.zoom...book.limits.max.zoom).contains(p.zoom) {
                            axis("Zoom", \.zoom, p, book.limits)
                        } else {
                            Text("Zoom \(p.zoom) outside \(book.limits.min.zoom)…\(book.limits.max.zoom). Reset zoom on the camera.")
                        }
                        if !rig.note.isEmpty { Text(rig.note).font(.callout).foregroundStyle(.orange) }
                    }.frame(maxWidth: .infinity).disabled(!live)
                    VStack(alignment: .leading, spacing: StudioLayout.padding) {
                        if !horizontal { Divider() }
                        Text("Scenes and moves are saved on this Mac. The Pocket moves the physical gimbal.")
                            .font(.caption).foregroundStyle(.secondary)
                        Toggle("Restore on connection", isOn: option(\.automatic)).disabled(book.identity == nil)
                            .help("May move this camera automatically when it reconnects. Keep the gimbal clear.")
                        DisclosureGroup("Direction") {
                            Toggle("Reverse pan", isOn: option(\.reversePan))
                            Toggle("Reverse tilt", isOn: option(\.reverseTilt))
                        }
                        Divider()
                        HStack {
                            Text("Recall (sec)")
                            TextField("Recall seconds", value: $rig.transitionSeconds, format: .number)
                                .textFieldStyle(.roundedBorder).monospacedDigit()
                                .help("Zero recalls immediately. Enter seconds for an eased gimbal move.")
                        }
                        moves(book).disabled(!rig.inRange)
                    }.frame(maxWidth: .infinity).disabled(!live)
                } else if !rig.note.isEmpty {
                    Text(rig.note).font(.callout).foregroundStyle(.orange)
                } else {
                    Text(live ? "Connecting to USB controls…" : "Controls become available with a live camera.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .disabled(rig.cameraControl)
            .padding(StudioLayout.padding)
            .toggleStyle(.switch).controlSize(.small)
        }
        .onDisappear { rig.stopJog() }
        .confirmationDialog("Move to the camera’s home position?", isPresented: $confirmHome, titleVisibility: .visible) {
            Button("Move to home") {
                guard let p = rig.pose, var home = rig.limits?.home else { return }
                home.zoom = p.zoom; rig.manual(home)
            }
        } message: { Text("Pan and tilt will return to the device defaults. Zoom stays unchanged.") }
    }

    private func option(_ key: WritableKeyPath<ShotBook, Bool>) -> Binding<Bool> {
        Binding(get: { rig.book?[keyPath: key] ?? false }, set: { value in rig.change { $0[keyPath: key] = value } })
    }

    @ViewBuilder private func moves(_ book: ShotBook) -> some View {
        HStack {
            Text("Camera move").font(.headline)
            Spacer()
            Menu("Add keyframe") {
                ForEach(book.shots) { shot in Button(shot.name) { rig.sequence.append(shot) } }
            }.fixedSize().disabled(book.shots.isEmpty || rig.motion != nil)
        }
        if !rig.sequence.isEmpty {
            ForEach(Array(rig.sequence.enumerated()), id: \.offset) { index, shot in
                HStack {
                    Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary)
                    Text(shot.name).lineLimit(1)
                    Spacer()
                    Button("Remove \(shot.name)", systemImage: "minus.circle") { rig.sequence.remove(at: index) }
                        .labelStyle(.iconOnly).buttonStyle(.plain).disabled(rig.motion != nil)
                }
            }
            TextField("Seconds per leg", value: $rig.legSeconds, format: .number)
                .textFieldStyle(.roundedBorder).disabled(rig.motion != nil)
            HStack {
                if rig.motion != nil {
                    Button("Stop move") { rig.stopAutomation() }
                } else {
                    Button("Play from here", systemImage: "play.fill") { rig.run(seconds: rig.legSeconds) }
                        .disabled(rig.legSeconds <= 0)
                    Button("Clear") { rig.sequence.removeAll() }
                }
            }
        }
    }

    private func axis(_ name: String, _ key: WritableKeyPath<Pose, Int>, _ current: Pose, _ limits: Limits) -> some View {
        let zoom = key == \.zoom
        let actual = current[keyPath: key]
        let goal = (rig.target ?? current)[keyPath: key]
        func label(_ raw: Int) -> String {
            zoom ? "\(raw) raw" : String(format: "%.1f°", Double(raw) / Double(Pose.unitsPerDegree))
        }
        return VStack(spacing: 4) {
            HStack {
                Text(name)
                Spacer()
                Text(label(actual)).monospacedDigit()
                if goal != actual {
                    Text("→ " + label(goal)).monospacedDigit().foregroundStyle(StudioLayout.accent)
                }
                if zoom {
                    Button("Reset zoom", systemImage: "arrow.counterclockwise", action: rig.resetZoom)
                        .labelStyle(.iconOnly).buttonStyle(.plain).keyboardShortcut("0")
                        .help("Reset to camera zoom default  ⌘0")
                }
            }
            HStack(spacing: 8) {
                if zoom { zoomButton(-1) }
                Slider(value: Binding(get: { Double(goal) }, set: { raw in
                    var next = rig.target ?? current
                    next[keyPath: key] = Int(raw.rounded())
                    rig.manual(next)
                }), in: Double(limits.min[keyPath: key])...Double(limits.max[keyPath: key]), step: Double(limits.step[keyPath: key]))
                .accessibilityLabel(name).accessibilityValue(label(actual))
                if zoom { zoomButton(1) }
            }
        }
    }
    private func zoomButton(_ direction: Int) -> some View {
        Button { rig.zoom(direction) } label: {
            Image(systemName: direction > 0 ? "plus" : "minus")
                .frame(width: StudioLayout.unit, height: StudioLayout.unit).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(direction > 0 ? "Zoom in" : "Zoom out")
    }
}

struct Joystick: View {
    let rig: Rig
    // A two-button-wide knob, one button of throw and a ring of one-button arrows.
    private let unit = StudioLayout.unit
    var body: some View {
        ZStack {
            Circle().fill(StudioLayout.desk)
            Circle().strokeBorder(.quaternary)
            Circle().inset(by: unit).stroke(.tertiary, lineWidth: 1)
            arrow("up", 0, 1)
            arrow("down", 0, -1)
            arrow("left", -1, 0)
            arrow("right", 1, 0)
            StickPad(changed: rig.jog, ended: rig.stopJog)
                .frame(width: unit * 4, height: unit * 4)
                .accessibilityLabel("Aim camera").accessibilityHint("Use arrow buttons for individual steps.")
                .help("Drag and hold to aim. Release to stop sending steps.")
        }.frame(width: 6 * unit, height: 6 * unit)
    }
    private func arrow(_ icon: String, _ x: Int, _ y: Int) -> some View {
        Button { rig.nudge(x, y) } label: {
            Image(systemName: "chevron." + icon).font(.headline)
                .frame(width: unit, height: unit).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(icon.capitalized)
            .offset(x: CGFloat(x) * 2.5 * unit, y: -CGFloat(y) * 2.5 * unit)
    }
}
