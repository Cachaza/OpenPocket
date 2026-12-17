import SwiftUI
import PocketMCP

struct AutomationPanel: View {
    @ObservedObject var studio: Studio
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: StudioLayout.padding) {
            Toggle("Local MCP", isOn: Binding(get: { studio.port != nil }, set: studio.enableMCP))
                .toggleStyle(.switch).controlSize(.small)
            Text("Trusted apps on this Mac can move the camera, record, change settings and import clips.")
                .font(.caption).foregroundStyle(.secondary)
            if studio.port != nil {
                Toggle("Allow virtual camera start this session", isOn: $studio.allowRemoteSharing)
                    .toggleStyle(.switch).controlSize(.small)
                Toggle("Share preview frames", isOn: Binding(get: { studio.shareMCPFrames }, set: studio.setFrameSharing))
                    .toggleStyle(.switch).controlSize(.small)
                Text("Clients can request a JPEG of the live view and may send it to their AI provider.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Copy config", systemImage: "doc.on.doc") { copy(false) }
                    Button("Copy AI prompt", systemImage: "text.bubble") { copy(true) }
                }.controlSize(.small)
                Text(note.isEmpty ? "Register once in a local stdio client. Reconnect after updates." : note)
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                HStack {
                    Text("Activity").font(.headline)
                    Spacer()
                    Button("Clear") { studio.activity.removeAll(); studio.remoteChange = nil }.disabled(studio.activity.isEmpty)
                }
                if studio.activity.isEmpty { Text("No activity this session").foregroundStyle(.secondary) }
                LazyVStack(alignment: .leading, spacing: StudioLayout.padding) {
                    ForEach(studio.activity.reversed(), id: \.id) { item in
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.date, style: .time).foregroundStyle(.secondary).monospacedDigit()
                            Text(item.label)
                        }.font(.callout)
                    }
                }
            }
        }
    }

    private func copy(_ prompt: Bool) {
        do {
            guard let directory = Bundle.main.executableURL?.deletingLastPathComponent() else {
                throw CommandError("Open the built OpenPocket app first.")
            }
            let helper = directory.appending(path: "OpenPocketMCP")
            guard FileManager.default.isExecutableFile(atPath: helper.path) else {
                throw CommandError("Missing executable at \(helper.path). Rebuild the app with Scripts/build.sh.")
            }
            let value = try prompt ? Discovery.prompt(helper: helper) : Discovery.configuration(helper: helper)
            let clipboard = NSPasteboard.general
            clipboard.clearContents()
            guard clipboard.setString(value, forType: .string) else { throw CommandError("Clipboard unavailable. Try again.") }
            note = prompt ? "Setup prompt copied. Paste into your AI client." : "Configuration copied. Update it if you move the app."
        } catch { note = error.localizedDescription }
    }
}

struct ActivityButton: View {
    @ObservedObject var studio: Studio
    @State private var show = false
    var body: some View {
        Button { show.toggle() } label: {
            HStack(spacing: StudioLayout.padding / 2) {
                Image(systemName: "terminal")
                if studio.port != nil {
                    Text(studio.activity.isEmpty ? "MCP" : "MCP · \(studio.activity.count)")
                        .font(.caption.weight(.medium)).monospacedDigit()
                }
            }.foregroundStyle(studio.port == nil ? Color.secondary : StudioLayout.accent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("MCP activity")
        .help(studio.remoteChange?.label ?? "Local MCP configuration and activity")
        .popover(isPresented: $show) {
            ScrollView { AutomationPanel(studio: studio).padding() }
                .frame(width: StudioLayout.inspector + StudioLayout.unit, height: StudioLayout.inspector)
                .preferredColorScheme(.dark)
        }
    }
}
