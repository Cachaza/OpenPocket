import SwiftUI
import PocketKit
import AVFoundation

enum StudioLayout {
    // Measured macOS regular button height is 24 pt. Keep the existing 304 pt
    // inspector and 96 pt thumbnails. Start at a 960 × 540 (quarter-UHD) monitor.
    static let frameFacesSymbol = "person.fill.viewfinder"
    static let unit: CGFloat = 24
    static let inspector: CGFloat = 304
    static let tile = unit * 4
    static let railHeight = tile * 9 / 16 + unit * 2
    static let transportHeight = unit * 3

    // In a tall tile the side inspector can cost more image area than a
    // horizontal panel. Compare the two aspect-fitted image rectangles.
    static func bottomHeight(in size: CGSize, source: CGSize, turns: Int, rail: Bool, wireless: Bool = false) -> CGFloat? {
        // The extra wireless row measured 20 pt plus the bottom inset.
        let available = size.height - transportHeight - (rail ? railHeight : 0) - (wireless ? 20 + padding : 0)
        guard available - inspector >= 270 else { return nil }
        let side = CGSize(width: size.width - inspector, height: available)
        let below = CGSize(width: size.width, height: available - inspector)
        let beside = ControlInput.fittedFrame(size: side, source: source, turns: turns)
        let above = ControlInput.fittedFrame(size: below, source: source, turns: turns)
        guard above.width > beside.width else { return nil }
        return max(inspector, available - max(270, above.height))
    }

    static let padding = unit / 2
    static let accent = Color(red: 0.22, green: 0.86, blue: 0.77) // App icon lens
    static let desk = Color(white: 0.105)
    static let surface = Color(white: 0.145)
}

enum Pane: String, CaseIterable {
    case capture = "Record", look = "Adjust", frame = "Automate"
}

struct StudioView: View {
    @ObservedObject var studio: Studio
    @ObservedObject var receiver: StatusReceiver
    @State private var showWireless = false
    private var wireless: Bool { !studio.live && receiver.wifiConnected }
    @State private var inspector = false
    @State private var focusPoint = false
    @AppStorage("showPositions") private var positions = false
    @State private var pane = Pane.capture
    @State private var monitorOnly = false
    @State private var inspect: CGPoint?
    @GestureState private var holding = false
    @State private var selection: CGRect?
    @State private var wirelessOrigin: WirelessPose?
    @State private var lastMove = Date.distantPast
    @State private var sentTarget: CGPoint?
    private var videoSize: CGSize { wireless ? (receiver.previewSize ?? studio.sourceSize) : studio.sourceSize }
    @State private var pinned = false
    @AppStorage("guideThirds") private var thirds = false
    @AppStorage("guideCenter") private var center = false
    @AppStorage("guidePortrait") private var portrait = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 0) {
            if !monitorOnly || studio.autoFrameTask != nil || studio.sharing { workspaceBar }
            GeometryReader { proxy in
                let height = inspector && !monitorOnly
                    ? StudioLayout.bottomHeight(in: proxy.size, source: videoSize, turns: studio.look.turns, rail: positions && !wireless, wireless: wireless)
                    : nil
                let layout = height == nil ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    VStack(spacing: 0) {
                        monitor
                        if wireless {
                            CardTransport(studio: studio, receiver: receiver, scenes: studio.wirelessScenes, focus: focusPoint)
                        } else { Transport(studio: studio, open: show) }
                        if positions && !monitorOnly && !wireless {
                            Divider()
                            Positions(rig: studio.rig, studio: studio)
                        }
                    }
                    if inspector && !monitorOnly {
                        VStack(spacing: 0) {
                            HStack {
                                Text(pane == .capture ? (wireless ? "Camera" : "Capture") : pane.rawValue).font(.headline)
                                Spacer()
                                Button("Close inspector", systemImage: "xmark.circle.fill") { inspector = false }
                                    .buttonStyle(.plain).foregroundStyle(.secondary).labelStyle(.iconOnly)
                            }.padding(StudioLayout.padding)
                            Divider()
                            inspectorContent(horizontal: height != nil)
                        }
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: StudioLayout.padding))
                        .overlay { RoundedRectangle(cornerRadius: StudioLayout.padding).strokeBorder(.quaternary) }
                        .padding(StudioLayout.padding / 2)
                        .frame(width: height == nil ? StudioLayout.inspector : nil, height: height)
                    }
                }
            }
            .disabled(studio.autoFrameTask != nil)
            if !studio.routeNote.isEmpty {
                HStack {
                    Label(studio.routeNote, systemImage: "mic.fill")
                    Spacer()
                    Button("Dismiss") { studio.routeNote = "" }
                }.padding(.horizontal, StudioLayout.padding).padding(.vertical, StudioLayout.padding / 2)
            }
            if !studio.error.isEmpty || !studio.framingIssue.isEmpty {
                Divider()
                HStack {
                    Label(studio.error.isEmpty ? studio.framingIssue : studio.error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Spacer()
                    Button("Dismiss") {
                        if studio.error.isEmpty { studio.framingIssue = "" } else { studio.error = "" }
                    }
                }.padding(StudioLayout.padding)
            }
        }
        .background(StudioLayout.desk)
        .preferredColorScheme(.dark)
        .tint(StudioLayout.accent)
        .background(WindowLevel(pinned: pinned))
        .frame(minWidth: 480 + (inspector && !monitorOnly ? StudioLayout.inspector + 1 : 0), minHeight: 540)
        .toolbar { tools }
        .onChange(of: wireless) {
            studio.framingIssue = ""
            if wireless { showWireless = false }; inspect = nil; focusPoint = false
        }
        .onChange(of: receiver.wifiActive) { if !studio.live && !receiver.wifiActive && !receiver.wifiMessage.isEmpty { showWireless = true } }
        .popover(isPresented: $showWireless) {
            VStack(alignment: .leading, spacing: StudioLayout.padding) {
                WiFiControls(receiver: receiver)
                if !receiver.wifiConnected {
                    Divider()
                    WirelessControls(receiver: receiver)
                }
            }.padding().frame(width: StudioLayout.inspector)
        }
        .alert("Save scene", isPresented: $studio.namingScene) {
            TextField("Scene name", text: $studio.sceneName)
            Button("Cancel", role: .cancel) {}
            Button("Save", action: studio.saveScene)
                .disabled(studio.sceneName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert("No microphone signal", isPresented: $studio.confirmSilence) {
            Button("Cancel", role: .cancel) {}
            Button("Record anyway") { studio.startTake() }
        } message: {
            Text(studio.mix.scale == 0 ? "Mac recording audio is muted or at zero. This take will start silently." : "All channels are silent. Check mute on the Pocket itself first, then check the transmitter or choose another input in Capture.")
        }
        .onChange(of: holding) { if !holding { endDrag() } }
        .onChange(of: receiver.wifiName) { endDrag() }
        .onChange(of: studio.rig.cameraControl) { if studio.rig.cameraControl { focusPoint = false }; endDrag() }
        .onChange(of: phase) {
            if phase != .active { studio.rig.stopJog(); endDrag() }
        }
        .onChange(of: studio.live) { if !studio.live { studio.rig.stopJog(); inspect = nil } }
        .onChange(of: studio.look.turns) { inspect = nil }
        .onChange(of: studio.look.mirror) { inspect = nil }
        .onExitCommand {
            if studio.autoFrameTask != nil { studio.autoFrameTask?.cancel() }
            else if selection != nil { selection = nil }
            else if focusPoint { focusPoint = false }
            else if studio.countdown > 0 { studio.cancelCountdown() }
            else if inspect != nil { inspect = nil }
            else if monitorOnly { monitorOnly = false }
            else if inspector { inspector = false }
            else { studio.rig.stopAutomation() }
        }
    }

    private var workspaceBar: some View {
        HStack(spacing: StudioLayout.padding) {
            ForEach(Pane.allCases, id: \.self) { item in
                Button {
                    if pane == item { inspector.toggle() }
                    else { pane = item; inspector = item != .capture }
                    if pane == .frame && studio.live { positions = true }
                    if pane == .capture { positions = false }
                } label: {
                    Label(item.rawValue, systemImage: item == .capture ? "record.circle" : item == .look ? "slider.horizontal.3" : "square.stack.3d.up")
                        .font(.callout.weight(.medium)).fixedSize()
                        .padding(.horizontal, StudioLayout.padding)
                        .frame(height: StudioLayout.unit + StudioLayout.padding/2)
                        .foregroundStyle(item == pane ? StudioLayout.accent : Color.secondary)
                        .background(item == pane ? StudioLayout.accent.opacity(0.13) : .clear, in: Capsule())
                        .contentShape(Capsule())
                }.help(item == pane ? "Show or hide inspector" : "Switch workspace")
            }
            Spacer(minLength: 0)
            if receiver.wifiConnected || studio.autoFrameTask != nil {
                AutoFrameButton(studio: studio, rig: studio.rig, receiver: receiver)
            }
            if studio.sharing {
                Button("Stop sharing", systemImage: "video.fill", action: studio.toggleSharing)
                    .foregroundStyle(StudioLayout.accent).disabled(studio.sharePending)
            }
            if wireless {
                Button("Connection", systemImage: "wifi") { showWireless = true }.labelStyle(.iconOnly)
            }
            ActivityButton(studio: studio)
        }.buttonStyle(.plain).padding(.horizontal, StudioLayout.padding).padding(.vertical, StudioLayout.padding / 2)
    }

    @ViewBuilder private func inspectorContent(horizontal: Bool) -> some View {
        switch pane {
        case .frame where wireless:
            ScrollView {
                VStack(alignment: .leading, spacing: StudioLayout.padding) {
                    WirelessScenesPanel(scenes: studio.wirelessScenes)
                    Divider()
                    AutomationPanel(studio: studio)
                }.padding(StudioLayout.padding)
            }
        case .frame: Framing(rig: studio.rig, live: studio.live, horizontal: horizontal)
        case .look: LookPanel(studio: studio)
        case .capture where wireless: CardInspector(studio: studio, receiver: receiver, horizontal: horizontal)
        case .capture: CapturePanel(studio: studio)
        }
    }

    private func show(_ next: Pane) { monitorOnly = false; inspector = true; pane = next }

    private func endDrag() {
        studio.rig.endGrab()
        wirelessOrigin = nil; sentTarget = nil; lastMove = .distantPast; selection = nil
    }

    private func aimDrag(_ value: DragGesture.Value, size: CGSize, final: Bool) {
        guard wireless, !focusPoint, !studio.rig.cameraControl, inspect == nil else { return }
        if wirelessOrigin == nil { wirelessOrigin = receiver.wirelessPose }
        guard let origin = wirelessOrigin else {
            if final { studio.framingIssue = "Wait for fresh wireless gimbal readings." }
            return
        }
        // Coalesce pointer events to the Pocket's observed 10 Hz attitude cadence.
        if !final && Date().timeIntervalSince(lastMove) < 0.1 { return }
        let delta = ControlInput.grabAngles(from: value.startLocation, to: value.location, size: size,
                                            turns: studio.look.turns, mirror: studio.look.mirror, zoom: receiver.wirelessZoom ?? 1)
        let pan = origin.pan + Int((delta.x * 1800 / .pi).rounded())
        let tilt = origin.tilt + Int((delta.y * 1800 / .pi).rounded())
        let target = CGPoint(x: pan, y: tilt)
        guard sentTarget != target else { return }
        lastMove = Date()
        do { try studio.aimWireless(pan: pan, tilt: tilt); sentTarget = target }
        catch { if final { studio.framingIssue = error.localizedDescription } }
    }

    private var monitor: some View {
        ZStack {
            Color.black
            if studio.live || (wireless && receiver.previewSize != nil) {
                GeometryReader { proxy in
                    let image = ControlInput.fittedFrame(size: proxy.size, source: videoSize, turns: studio.look.turns)
                    Viewfinder(zoom: { if studio.live { studio.rig.zoom($0) } }, inspect: inspect, pipeline: studio.media.pipeline,
                               grabCursor: inspect != nil || studio.rig.cameraControl || focusPoint ? nil : holding ? .closedHand : .openHand,
                               warnings: studio.clipping, peaking: studio.peaking)
                        .frame(width: image.width, height: image.height)
                        .contentShape(Rectangle())
                        .gesture(DragGesture().updating($holding) { _, state, _ in state = true }
                            .onChanged { value in
                                guard inspect == nil, !focusPoint else { return }
                                if studio.rig.cameraControl {
                                    if studio.receiver.wifiConnected, !receiver.requestingTarget, receiver.trackingLabel != "locked" {
                                        selection = CGRect(origin: value.startLocation, size: value.translation).standardized
                                    }
                                    return
                                }
                                if wireless { aimDrag(value, size: image.size, final: false); return }
                                studio.rig.drag(from: value.startLocation, to: value.location, size: image.size,
                                                turns: studio.look.turns, mirror: studio.look.mirror)
                            }.onEnded { value in
                                defer { endDrag() }
                                if wireless && !studio.rig.cameraControl && !focusPoint { aimDrag(value, size: image.size, final: true); return }
                                guard selection != nil, studio.rig.cameraControl, studio.receiver.wifiConnected else { return }
                                do {
                                    let box = try ControlInput.cameraBox(CGRect(origin: value.startLocation, size: value.translation),
                                        size: image.size, turns: studio.look.turns, mirrored: studio.look.mirror)
                                    try studio.selectTarget(box)
                                } catch { studio.framingIssue = error.localizedDescription }
                            })
                        .onTapGesture { location in
                            if wireless && focusPoint && inspect == nil {
                                let tap = ControlInput.cameraPoint(location, size: image.size, turns: studio.look.turns, mirrored: studio.look.mirror)
                                do { try studio.changeLens(focus: tap); studio.framingIssue = "" }
                                catch { studio.framingIssue = error.localizedDescription }
                            } else {
                                inspect = inspect == nil ? CGPoint(x: location.x / image.width, y: location.y / image.height) : nil
                            }
                        }
                        .overlay(alignment: .top) {
                            if inspect == nil {
                                ZStack {
                                    Guides(thirds: thirds, center: center, portrait: portrait)
                                    if let selection, holding {
                                        Path { path in path.addRect(selection) }
                                            .stroke(.white, lineWidth: 2).clipped()
                                    }
                                    if studio.look.radial == 0 || studio.look.compareOriginal {
                                        CameraBox(receiver: studio.receiver, turns: studio.look.turns, mirror: studio.look.mirror)
                                    }
                                }.allowsHitTesting(false)
                            } else {
                                Text("Focus check · Preview only · Click to return").font(.callout.weight(.medium))
                                    .padding(StudioLayout.padding).background(.ultraThinMaterial, in: Capsule())
                                    .padding().allowsHitTesting(false)
                            }
                        }
                        .position(x: image.midX, y: image.midY)
                        .help(inspect == nil ? "Click to inspect sharpness. " + (studio.rig.cameraControl ? "Drag around a subject with Wi-Fi connected. ⌘T for manual control." : (wireless ? "Drag to reframe. Use arrows for one degree." : "Drag to reframe. Scroll for zoom.")) : "Click to exit the magnified preview.")
                }
                if wireless && !monitorOnly && inspect == nil {
                    WirelessControlsOverlay(studio: studio, receiver: receiver, scenes: studio.wirelessScenes, focus: $focusPoint)
                }
                if wireless && studio.histogram && inspect == nil && !monitorOnly {
                    VStack { Spacer(); HStack { HistogramMonitor(pipeline: studio.media.pipeline); Spacer() }; Spacer() }.padding()
                        .allowsHitTesting(false)
                }
                if !wireless && !monitorOnly && inspect == nil {
                    MonitorControls(studio: studio, rig: studio.rig, showStick: !inspector || pane != .frame,
                                    openScenes: { positions.toggle() })
                }
                if studio.look.gestures {
                    VStack {
                        Spacer()
                        Label(studio.handLabel.isEmpty ? "Hand controls on" : studio.handLabel, systemImage: "hand.raised")
                            .padding(StudioLayout.padding).background(.ultraThinMaterial, in: Capsule()).padding()
                    }.allowsHitTesting(false)
                }
                if studio.countdown > 0 {
                    Button(action: studio.cancelCountdown) {
                        VStack {
                            Text("\(studio.countdown)").font(.system(size: StudioLayout.tile, weight: .semibold, design: .rounded))
                            Text("Cancel countdown").font(.headline)
                        }.padding().background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: StudioLayout.padding))
                    }.buttonStyle(.plain)
                }
            } else if wireless {
                Label(receiver.previewMessage.isEmpty ? "Select Video on the Pocket" : receiver.previewMessage,
                      systemImage: "wifi").padding()
            } else {
                VStack(spacing: StudioLayout.padding) {
                    Image(systemName: studio.awaitingAccess || studio.accessDenied ? "lock.shield" : "video.slash")
                        .font(.largeTitle).foregroundStyle(StudioLayout.accent)
                    Text(studio.status).font(.title2.weight(.semibold))
                    if studio.awaitingAccess {
                        Text("Choose Allow in the macOS permission dialog.").foregroundStyle(.secondary)
                    } else if studio.accessDenied {
                        Button("Open Camera Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                        }
                    } else {
                        Button("Connect wirelessly", systemImage: "wifi") { showWireless = true }
                            .buttonStyle(.borderedProminent)
                        Button("Retry USB", systemImage: "arrow.clockwise") { studio.configure() }.disabled(studio.locked)
                        if !receiver.wifiMessage.isEmpty { Text(receiver.wifiMessage) }
                        if !receiver.sdMessage.isEmpty { Text(receiver.sdMessage).foregroundStyle(.orange) }
                    }
                }.multilineTextAlignment(.center).padding()
            }
        }.frame(minWidth: 480, minHeight: 270)
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            HStack {
                Circle().fill(studio.recording || receiver.cardBusy ? Color.red : studio.live || wireless ? StudioLayout.accent : .secondary)
                    .frame(width: 8, height: 8)
                Text(studio.live || wireless ? "Pocket 3" : "OpenPocket").fontWeight(.semibold)
                if wireless || studio.live { Image(systemName: wireless ? "wifi" : "cable.connector").help(wireless ? "Wi-Fi" : "USB") }
                BatteryIndicator(receiver: studio.receiver)
                if wireless, let size = receiver.previewSize {
                    Text("Preview  \(String(Int(size.width))) × \(String(Int(size.height)))").foregroundStyle(.secondary)
                }
                if wireless && receiver.pocketMic?.muted == true {
                    Label("Pocket muted", systemImage: "mic.slash.fill").foregroundStyle(.red)
                }
                if !wireless && !studio.micID.isEmpty && studio.mix.scale == 0 {
                    Label("Muted", systemImage: "mic.slash.fill").foregroundStyle(.red)
                }
                if studio.live {
                    Text("\(studio.status)  ·  \(studio.fps) fps").foregroundStyle(.secondary).monospacedDigit()
                }
            }.lineLimit(1)
        }
        ToolbarItemGroup {
            Menu {
                Toggle("Rule of thirds", isOn: $thirds).keyboardShortcut("g")
                Toggle("Center mark", isOn: $center)
                Toggle("Portrait crop · 9∶16", isOn: $portrait)
                Divider()
                Button("Hide all guides") { thirds = false; center = false; portrait = false }
            } label: { Label("Framing guides", systemImage: "grid") }
                .foregroundStyle(thirds || center || portrait ? StudioLayout.accent : .primary)
                .help("Framing guides appear only on this monitor")
            Button("Rotate preview", systemImage: "rotate.right", action: studio.rotate).help("Rotate preview only")
            Button("Mirror preview", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right", action: studio.mirror)
                .foregroundStyle(studio.look.mirror ? StudioLayout.accent : .primary).help("Mirror preview only")
            Button("Keep on top", systemImage: pinned ? "pin.fill" : "pin") { pinned.toggle() }
                .help("Keep this window above other apps")
        }
        ToolbarItemGroup {
            if !wireless { Button("Scenes", systemImage: "rectangle.stack") {
                if monitorOnly { monitorOnly = false; positions = true } else { positions.toggle() }
            }.help("Show or hide positions") }
            Button(monitorOnly ? "Show controls" : "Focus on preview", systemImage: monitorOnly ? "arrow.down.right.and.arrow.up.left" : "viewfinder") {
                monitorOnly.toggle()
            }.keyboardShortcut("f", modifiers: [.command, .shift]).help("Toggle focus mode")
            Button("Inspector", systemImage: "sidebar.right") {
                if monitorOnly { monitorOnly = false; inspector = true } else { inspector.toggle() }
            }.keyboardShortcut("i", modifiers: [.command,.option]).help("Show or hide camera controls")
        }
    }
}

private struct WindowLevel: NSViewRepresentable {
    let pinned: Bool
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        let level: NSWindow.Level = pinned ? .floating : .normal
        if let window = view.window, window.level != level { window.level = level }
    }
}

struct Guides: View {
    let thirds, center, portrait: Bool
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            let mid = CGPoint(x: size.width / 2, y: size.height / 2)
            if thirds {
                for part in [1.0/3, 2.0/3] {
                    lines.move(to: CGPoint(x: size.width * part, y: 0))
                    lines.addLine(to: CGPoint(x: size.width * part, y: size.height))
                    lines.move(to: CGPoint(x: 0, y: size.height * part))
                    lines.addLine(to: CGPoint(x: size.width, y: size.height * part))
                }
            }
            if center {
                let r = StudioLayout.padding
                lines.move(to: CGPoint(x: mid.x - r, y: mid.y)); lines.addLine(to: CGPoint(x: mid.x + r, y: mid.y))
                lines.move(to: CGPoint(x: mid.x, y: mid.y - r)); lines.addLine(to: CGPoint(x: mid.x, y: mid.y + r))
            }
            if portrait {
                let box = ControlInput.fittedFrame(size: size, source: CGSize(width: 9, height: 16), turns: 0)
                var mask = Path(CGRect(origin: .zero, size: size)); mask.addRect(box)
                context.fill(mask, with: .color(.black.opacity(0.5)), style: .init(eoFill: true))
                lines.addRect(box)
            }
            // Contrasting keyline keeps guides legible over both white and black subjects.
            context.stroke(lines, with: .color(.black.opacity(0.45)), lineWidth: 2)
            context.stroke(lines, with: .color(.white.opacity(0.8)), lineWidth: 1)
        }.accessibilityHidden(true)
    }
}

private struct AutoFrameButton: View {
    @ObservedObject var studio: Studio
    @ObservedObject var rig: Rig
    @ObservedObject var receiver: StatusReceiver

    var body: some View {
        let busy = studio.autoFrameTask != nil
        Button {
            if busy { studio.autoFrameTask?.cancel() }
            else {
                do { try studio.startAutoFrame() }
                catch { studio.framingIssue = error.localizedDescription }
            }
        } label: {
            ViewThatFits(in: .horizontal) {
                Label(busy ? "Cancel" : "Auto frame", systemImage: busy ? "stop.circle" : "viewfinder")
                Image(systemName: busy ? "stop.circle" : "viewfinder")
            }.monitorPill()
        }
        .disabled(!busy && !studio.canAutoFrame)
        .help(busy ? studio.autoFrameStatus : "Frame the DJI target or center subject once. Stops ActiveTrack, switches to manual control and moves the gimbal and zoom.")
    }
}

private struct CameraBox: View {
    @ObservedObject var receiver: StatusReceiver
    let turns: Int
    let mirror: Bool
    var body: some View {
        GeometryReader { proxy in
            if case let .locked(.some(box)) = receiver.tracking {
                let b = ControlInput.displayBox(box, turns: turns, mirrored: mirror)
                Rectangle().strokeBorder(.green, lineWidth: 2)
                    .frame(width: proxy.size.width * b.width, height: proxy.size.height * b.height)
                    .position(x: proxy.size.width * b.midX, y: proxy.size.height * b.midY)
                    .accessibilityLabel("DJI tracking target")
            }
        }
    }
}

private struct BatteryIndicator: View {
    @ObservedObject var receiver: StatusReceiver
    var body: some View {
        if let value = receiver.battery {
            Text("\(value)%").monospacedDigit().foregroundStyle(.secondary)
                .accessibilityLabel("Camera battery \(value) percent").help("Last battery report over Bluetooth")
        }
    }
}
