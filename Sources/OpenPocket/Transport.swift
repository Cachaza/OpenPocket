import SwiftUI
import AVFoundation
import PocketKit

struct Transport: View {
    @ObservedObject var studio: Studio
    @State private var discard: URL?
    let open: (Pane) -> Void
    private var time: String {
        String(format: "%02d:%02d:%02d", studio.seconds / 3600, studio.seconds / 60 % 60, studio.seconds % 60)
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: StudioLayout.padding) {
                HStack {
                    Button("Frame", systemImage: "move.3d") { open(.frame) }.help("Gimbal and keyframes")
                    Button("Look", systemImage: "camera.filters") { open(.look) }.help("Color and LUTs")
                    Button("Capture", systemImage: "slider.horizontal.3") { open(.capture) }.help("Recording and audio")
                }.labelStyle(.iconOnly).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: StudioLayout.padding) {
                    Button(action: studio.record) {
                        ZStack {
                            Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2)
                            if studio.countdown > 0 {
                                Image(systemName: "xmark").font(.title3.bold())
                            } else if studio.recording {
                                RoundedRectangle(cornerRadius: 4).fill(.red).frame(width: StudioLayout.unit, height: StudioLayout.unit)
                            } else if studio.busy {
                                ProgressView().controlSize(.small)
                            } else {
                                Circle().fill(.red).padding(5)
                            }
                        }.frame(width: StudioLayout.unit * 2, height: StudioLayout.unit * 2)
                            .contentShape(Circle())
                    }.buttonStyle(.plain).keyboardShortcut("r").accessibilityLabel(studio.recordLabel)
                        .help("\(studio.recordLabel)  ⌘R").disabled(!studio.enabledForRecording)
                        .opacity(studio.enabledForRecording ? 1 : 0.45)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(time).font(.system(.title3, design: .monospaced).weight(.medium))
                            .foregroundStyle(studio.recording ? Color.red : .primary)
                        if let left = studio.remainingSeconds, studio.recording {
                            Text(String(format: "≈ %d:%02d:%02d left", left/3600, left/60%60, left%60))
                                .font(.caption.monospacedDigit()).help("Estimate from bytes written and available disk capacity")
                        }
                        Text(caption).font(.caption).foregroundStyle(studio.dropped > 0 ? .orange : .secondary)
                    }
                }.fixedSize()
                HStack {
                    Spacer(minLength: 0)
                    if studio.recording {
                        Button(studio.paused ? "Resume" : "Pause", systemImage: studio.paused ? "play.fill" : "pause.fill",
                               action: studio.togglePause)
                            .labelStyle(.iconOnly).keyboardShortcut("p").help("Pause or resume the take  ⌘P")
                    }
                    Button("Save still", systemImage: "camera", action: studio.savePhoto)
                        .labelStyle(.iconOnly).keyboardShortcut("s", modifiers: [.command, .shift])
                        .disabled(!studio.live || studio.savingPhoto)
                        .help("Save a full preview JPEG, including orientation and look  ⇧⌘S")
                    if let photo = studio.lastPhoto {
                        Button("Last still", systemImage: "photo") { NSWorkspace.shared.activateFileViewerSelecting([photo]) }
                            .labelStyle(.iconOnly).help("Reveal last still · " + photo.lastPathComponent)
                    }
                    if let file = studio.lastFile, !studio.locked {
                        Button("Last take", systemImage: "play.rectangle") {
                            NSWorkspace.shared.activateFileViewerSelecting([file])
                        }.labelStyle(.iconOnly).help("Reveal last take · " + file.lastPathComponent)
                            .contextMenu {
                                Button("Record another take") { studio.record() }.disabled(!studio.enabledForRecording)
                                Button("Move last take to Trash…", role: .destructive) { discard = file }
                            }
                    }
                    Button("Recordings folder", systemImage: "folder", action: studio.revealFolder)
                        .keyboardShortcut("o").labelStyle(.iconOnly).help(studio.folder.path)
                }.frame(maxWidth: .infinity)
            }.padding(StudioLayout.padding)
            if !studio.summary.isEmpty && !studio.locked && studio.lastFile != nil {
                Text(studio.summary).font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled).padding(.bottom, StudioLayout.padding)
            }
        }.background(StudioLayout.surface)
            .confirmationDialog("Move this take to Trash?", isPresented: Binding(
                get: { discard != nil }, set: { if !$0 { discard = nil } }),
                titleVisibility: .visible, presenting: discard) { file in
                    Button("Move to Trash", role: .destructive) { studio.trashLastTake(file) }
                } message: { file in Text(file.lastPathComponent) }
    }

    private var caption: String {
        if studio.countdown > 0 { return "Starts in \(studio.countdown)s" }
        if studio.busy && !studio.recording { return studio.recordLabel }
        if studio.paused { return "Paused" }
        if studio.recording { return studio.dropped == 0 ? "Recording" : "\(studio.dropped) dropped" }
        if studio.recordDelay > 0 { return "\(studio.recordDelay)s delay" }
        return studio.look.bake ? "With look" : "Clean video"
    }
}

struct Positions: View {
    @ObservedObject var rig: Rig
    @ObservedObject var studio: Studio
    @State private var naming = false
    @State private var name = ""
    @State private var editing: Shot?
    @State private var deleting: Shot?

    var body: some View {
        HStack(spacing: StudioLayout.padding) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Scenes").font(.headline)
                Button("Save", systemImage: "plus", action: studio.newScene)
                    .disabled(!studio.live || !rig.readyToSave)
                    .accessibilityLabel("Save position").help("Save the current position  ⌘S")
            }
            Divider().frame(height: StudioLayout.unit * 2)
            if let shots = rig.book?.shots, !shots.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: StudioLayout.padding) {
                        ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                            tile(shot, number: index + 1)
                        }
                    }.padding(.horizontal, 2)
                }.scrollIndicators(.automatic)
            } else {
                Text("Save a shot to recall its angle and zoom.").font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
        }
        .frame(height: StudioLayout.tile * 9 / 16 + StudioLayout.unit)
        .padding(StudioLayout.padding)
        .alert("Rename scene", isPresented: $naming) {
            TextField("Position name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let editing { rig.rename(editing, to: name) }
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog("Delete this saved position?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { shot in
            Button("Delete \(shot.name)", role: .destructive) { rig.remove(shot) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func tile(_ shot: Shot, number: Int) -> some View {
        let current = rig.pose.map { rig.limits?.near($0, shot.pose) == true } ?? false
        let moving = rig.target == shot.pose
        return Button {
            rig.recall(shot)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    if let image = NSImage(data: shot.thumbnail) {
                        Image(nsImage: image).resizable().scaledToFit()
                    } else { Image(systemName: "photo") }
                }
                .frame(width: StudioLayout.tile, height: StudioLayout.tile * 9 / 16)
                .background(.black)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(moving ? Color.orange : current ? StudioLayout.accent : .clear, lineWidth: 2)
                }
                HStack(spacing: 4) {
                    if current { Image(systemName: "checkmark").foregroundStyle(StudioLayout.accent) }
                    Text(shot.name).lineLimit(1)
                    Spacer(minLength: 0)
                    if number < 10 { Text("⌥\(number)").foregroundStyle(.secondary) }
                }.font(.caption)
            }.frame(width: StudioLayout.tile, alignment: .leading)
        }.buttonStyle(.plain).disabled(!studio.live || rig.cameraControl)
            .accessibilityLabel("Recall \(shot.name)").accessibilityValue(moving ? "Moving" : current ? "Current position" : "")
            .help("Recall \(shot.name) · Right-click for options")
            .contextMenu {
                Button("Add to move", systemImage: "plus") { rig.sequence.append(shot) }.disabled(rig.motion != nil)
                Button("Rename…", systemImage: "pencil") { editing = shot; name = shot.name; naming = true }
                Button("Delete…", systemImage: "trash", role: .destructive) { deleting = shot }
            }
    }
}
