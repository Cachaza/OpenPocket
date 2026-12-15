import SwiftUI
import PocketKit

@main
struct OpenPocket: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var studio = Studio()
    var body: some Scene {
        Window("OpenPocket", id: "studio") {
            StudioView(studio: studio, receiver: studio.receiver)
                .onAppear { delegate.studio = studio; studio.start() }
        }
        .defaultSize(width: 960 + StudioLayout.inspector, height: 540 + StudioLayout.transportHeight + StudioLayout.railHeight)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {}
            PositionCommands(rig: studio.rig, studio: studio)
            CommandMenu("Gimbal") {
                Button("Pan left") { studio.nudge(-1,0) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("Pan right") { studio.nudge(1,0) }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("Tilt up") { studio.nudge(0,1) }.keyboardShortcut(.upArrow, modifiers: [])
                Button("Tilt down") { studio.nudge(0,-1) }.keyboardShortcut(.downArrow, modifiers: [])
                Divider()
                Button("Zoom in") { studio.rig.zoom(1) }.keyboardShortcut("=")
                Button("Zoom out") { studio.rig.zoom(-1) }.keyboardShortcut("-")
                Divider()
                Button("Stop automation") { studio.rig.stopAutomation() }.keyboardShortcut(".", modifiers: .command)
            }
        }
        MenuBarExtra {
            Button("Show OpenPocket") {
                NSApp.activate()
                NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
            }
            Divider()
            Button(studio.recordLabel) {
                studio.record()
                if studio.confirmSilence { NSApp.activate(); NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil) }
            }.disabled(!studio.enabledForRecording)
            if studio.recording { Button(studio.paused ? "Resume" : "Pause") { studio.togglePause() } }
            Button("Save still") { studio.savePhoto() }.disabled(!studio.live || studio.savingPhoto)
            Button("Recordings folder") { studio.revealFolder() }
            Divider()
            Button("Quit OpenPocket") { NSApp.terminate(nil) }
        } label: {
            Label(studio.recording ? (studio.paused ? "Paused" : "Recording on Mac") : "OpenPocket",
                  systemImage: studio.recording ? (studio.paused ? "pause.circle.fill" : "record.circle.fill") : "video")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var studio: Studio?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let studio else { return .terminateNow }
        if studio.receiver.cardBusy {
            let alert = NSAlert()
            alert.messageText = "The Pocket may still be recording"
            alert.informativeText = "Quitting disconnects the Mac. Stop the recording on the Pocket if you leave now."
            alert.addButton(withTitle: "Keep OpenPocket open")
            alert.addButton(withTitle: "Disconnect and quit")
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        }
        studio.quitAfterRecording = true
        if studio.busy { studio.stopRecording() } else { studio.shutdown() }
        return .terminateLater
    }
}

private struct PositionCommands: Commands {
    @ObservedObject var rig: Rig
    @ObservedObject var studio: Studio
    var body: some Commands {
        CommandMenu("Scenes") {
            Button("Save scene…", action: studio.newScene).keyboardShortcut("s")
                .disabled(!studio.live || !rig.readyToSave)
            Toggle("Leave gimbal to Pocket", isOn: Binding(get: { rig.cameraControl }, set: studio.setCameraControl))
                .keyboardShortcut("t")
            Divider()
            if let shots = rig.book?.shots, !shots.isEmpty {
                ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                    // The single-digit keys are shortcuts only. The shot list has no count cap.
                    if index < 9 {
                        Button(shot.name) { rig.recall(shot) }
                            .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .option)
                            .disabled(!studio.live || rig.cameraControl)
                    } else {
                        Button(shot.name) { rig.recall(shot) }.disabled(!studio.live || rig.cameraControl)
                    }
                }
                Menu("Command shortcuts") {
                    ForEach(Array(shots.prefix(9).enumerated()), id: \.element.id) { index, shot in
                        Button(shot.name) { rig.recall(shot) }
                            .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                            .disabled(!studio.live || rig.cameraControl)
                    }
                }
            } else { Text("No saved scenes") }
        }
    }
}
