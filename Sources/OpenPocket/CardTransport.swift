import SwiftUI
import PocketKit

struct CardTransport: View {
    @ObservedObject var studio: Studio
    @ObservedObject var receiver: StatusReceiver
    @ObservedObject var scenes: WirelessScenes
    let focus: Bool
    @State private var error = ""

    var body: some View {
        let status = receiver.videoStatus
        let recording = status?.canStop == true
        let enabled = !receiver.sdPending && (recording || (status?.canStart == true && !receiver.changingSetting && !receiver.downloading && !scenes.busy))
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: StudioLayout.padding) {
                VStack(alignment: .leading, spacing: StudioLayout.padding / 3) {
                    if receiver.requestingTarget { Text(receiver.wifiMessage) }
                    else if receiver.trackingLabel == "locked" {
                        Label("ActiveTrack", systemImage: "viewfinder").foregroundStyle(StudioLayout.accent)
                    } else if scenes.busy { Text("Recalling scene…") }
                    else if studio.rig.cameraControl { Text("Drag a box to track") }
                    else if focus { Text("Click to focus") }
                    else if let pose = receiver.wirelessPose {
                        Text(String(format: "Pan %.1f°    Tilt %.1f°", Double(pose.pan)/10, Double(pose.tilt)/10)).monospacedDigit()
                    } else { Text("Waiting for gimbal…") }
                    if let s = status?.elapsed {
                        Text(String(format: "%02d:%02d:%02d", s/3600, s/60%60, s%60)).font(.title3.monospacedDigit())
                            .foregroundStyle(recording ? Color.red : .secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    error = ""
                    do { try receiver.recordOnCard(!recording) } catch { self.error = error.localizedDescription }
                } label: {
                    ZStack {
                        Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2)
                        if receiver.sdPending { ProgressView().controlSize(.small) }
                        else if recording { RoundedRectangle(cornerRadius: 4).fill(.red).frame(width: StudioLayout.unit, height: StudioLayout.unit) }
                        else { Circle().fill(.red).padding(5) }
                    }.frame(width: StudioLayout.unit*2, height: StudioLayout.unit*2).contentShape(Circle())
                }.buttonStyle(.plain).keyboardShortcut("r").disabled(!enabled).opacity(enabled ? 1 : 0.45)
                .accessibilityLabel(recording ? "Stop SD" : "Record to SD").help(recording ? "Stop SD  ⌘R" : "Record to SD  ⌘R")
                VStack(alignment: .trailing, spacing: StudioLayout.padding/3) {
                    if let format = receiver.videoFormat {
                        Text([format.name + " " + String(format.fps), receiver.color?.label].compactMap { $0 }.joined(separator: " · ")).fontWeight(.medium)
                    }
                    if let left = status?.storage?.seconds {
                        Label(String(format: "SD · %d:%02d:%02d left", left/3600,left/60%60,left%60), systemImage: "sdcard")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    } else { Text("Check SD card") }
                }.frame(maxWidth: .infinity, alignment: .trailing)
            }.padding(.horizontal, StudioLayout.padding).frame(minHeight: StudioLayout.transportHeight)
            if let second = receiver.takeAudio.firstMute {
                Label(String(format: "Pocket reported mute at %02d:%02d · Check the SD audio", second / 60, second % 60),
                      systemImage: "mic.slash.fill")
                    .font(.caption.monospacedDigit()).foregroundStyle(.orange)
            }
            Group {
                if !error.isEmpty { Text(error).foregroundStyle(.orange) }
                else if receiver.downloading || !receiver.importStatus.isEmpty && !receiver.cardBusy { Text(receiver.importStatus) }
                else if receiver.cardBusy || receiver.videoStatus == nil {
                    Text(receiver.sdMessage.isEmpty ? receiver.videoStatus?.state.label ?? "SD status unavailable" : receiver.sdMessage)
                }
                else if focus && !receiver.settingMessage.isEmpty { Text(receiver.settingMessage) }
                else { Text("Record to SD").foregroundStyle(.secondary) }
            }.font(.caption).lineLimit(2).padding(.bottom, StudioLayout.padding)
        }.background(StudioLayout.surface)
    }
}

struct CardInspector: View {
    @State private var importError = ""
    @ObservedObject var studio: Studio
    @ObservedObject var receiver: StatusReceiver
    let horizontal: Bool
    var body: some View {
        ScrollView {
            let layout = horizontal ? AnyLayout(HStackLayout(alignment: .top, spacing: StudioLayout.padding))
                                    : AnyLayout(VStackLayout(alignment: .leading, spacing: StudioLayout.padding))
            layout {
                PocketSettings(receiver: receiver, info: nil, fps: receiver.videoFormat?.fps ?? 0)
                    .disabled(receiver.videoStatus?.isVideo != true)
                Divider()
                VStack(alignment: .leading, spacing: StudioLayout.padding) {
                    PocketAudioControls(receiver: receiver)
                    Label("Audio records on the Pocket. No live playback on Mac.", systemImage: "speaker.slash")
                        .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    Toggle("Import latest clip after recording", isOn: $receiver.autoImport).disabled(receiver.cardBusy)
                    Text("Copies the newest MP4 only. Check the card for split takes.").font(.caption).foregroundStyle(.secondary)
                    Button("Import latest SD clip", systemImage: "square.and.arrow.down") {
                        do { try receiver.importLatest(); importError = "" }
                        catch { importError = error.localizedDescription }
                    }.disabled(receiver.videoStatus?.storage == nil || receiver.cardBusy || receiver.downloading)
                    if !importError.isEmpty { Text(importError).foregroundStyle(.orange) }
                    if !receiver.importStatus.isEmpty { Text(receiver.importStatus).font(.caption) }
                    if let clip = receiver.importedClip {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([clip]) }
                    }
                    Divider()
                    ExtensionSection(studio: studio, installer: studio.installer)
                    Divider()
                    AutomationPanel(studio: studio)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(StudioLayout.padding)
        }
    }
}
