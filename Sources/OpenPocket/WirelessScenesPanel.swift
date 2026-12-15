import SwiftUI

struct WirelessScenesPanel: View {
    @ObservedObject var scenes: WirelessScenes
    @State private var name = ""
    @State private var includeSettings = false
    @State private var issue = ""
    @State private var removing: WirelessScene?

    var body: some View {
        VStack(alignment: .leading, spacing: StudioLayout.padding) {
            HStack {
                Text("Wireless scenes").font(.headline)
                Spacer()
                if scenes.busy { Button("Cancel recall", action: scenes.stop) }
            }
            HStack {
                TextField("Scene name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if ready { save() } }
                Button("Save", systemImage: "plus", action: save).disabled(!ready)
            }
            Toggle("Include camera settings", isOn: $includeSettings)
                .help("Save colour, white balance, exposure and audio with this shot. Recall does not start recording.")
            if includeSettings {
                Text(scenes.settingsIssue.isEmpty
                     ? (scenes.hasMic ? "Includes channels, transmitter gain and mute." : "Includes channels only. No transmitter report.")
                     : scenes.settingsIssue)
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !issue.isEmpty {
                Text(issue).foregroundStyle(.orange).font(.callout)
            } else if !scenes.status.isEmpty {
                Text(scenes.status).font(.callout).foregroundStyle(.secondary)
            }
            if !scenes.busy && !scenes.unavailable.isEmpty {
                Text(scenes.unavailable).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(scenes.scenes) { scene in
                HStack {
                    Button {
                        run { try scenes.apply(scene) }
                    } label: {
                        HStack {
                            if let image = NSImage(data: scene.thumbnail) {
                                Image(nsImage: image).resizable().scaledToFit().frame(width: StudioLayout.tile)
                                    .accessibilityHidden(true)
                            }
                            VStack(alignment: .leading) {
                                Text(scene.name).fontWeight(.medium).lineLimit(1)
                                Text(scene.frame.description).font(.caption).monospacedDigit()
                                if let settings = scene.settings {
                                    Text(settings.summary).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!scenes.canSave)
                    .help("Move the Pocket to \(scene.name) · \(scene.frame.format) \(scene.frame.fps) fps")
                    Button("Delete \(scene.name)", systemImage: "trash", role: .destructive) { removing = scene }
                        .buttonStyle(.borderless).labelStyle(.iconOnly).disabled(scenes.busy)
                }
            }
            Divider()
            Toggle("Restore last framing on connection", isOn: Binding(
                get: { scenes.automatic },
                set: { enabled in run { try scenes.setAutomatic(enabled) } }
            )).disabled(scenes.busy || (!scenes.automatic && !scenes.canSave))
            Text("May move the gimbal on reconnect. Keep it clear and use a unique Pocket Wi-Fi name.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .toggleStyle(.switch).controlSize(.small)
        .confirmationDialog("Delete this wireless scene?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { scene in
            Button("Delete " + scene.name, role: .destructive) { run { try scenes.remove(scene) } }
        }
    }

    private var ready: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (includeSettings ? scenes.canSaveSettings : scenes.canSave)
    }

    private func run(_ action: () throws -> Void) {
        do { try action(); issue = "" }
        catch { issue = error.localizedDescription }
    }

    private func save() {
        run {
            try scenes.save(name, includeSettings: includeSettings)
            name = ""
        }
    }
}
