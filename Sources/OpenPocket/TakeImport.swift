import PocketKit

/// Only an app-initiated take with observed recording and a clean, idle stop
/// may trigger a copy. Never import an unrelated clip on connect or on failure.
struct TakeImport {
    private enum Phase { case off, armed, recording }
    private var phase = Phase.off
    private(set) var recordedSeconds = 0
    mutating func arm(enabled: Bool) { recordedSeconds = 0; phase = enabled ? .armed : .off }
    mutating func disarmUnconfirmed() { if phase == .armed { phase = .off } }
    mutating func receive(_ state: PocketVideoStatus?, enabled: Bool) -> Bool {
        guard let state, state.isVideo else { phase = .off; return false }
        if state.state == .recording { recordedSeconds = max(recordedSeconds, state.elapsed) }
        guard enabled else { phase = .off; return false }
        if state.state == .recording && phase == .armed { phase = .recording }
        guard state.state == .idle, !state.writing, phase == .recording else { return false }
        phase = .off
        return true
    }
}

/// Latch the first reported mute even if the Pocket is unmuted before
/// the operator next looks at the monitor. Elapsed time is in SD seconds.
struct TakeAudioCheck {
    private var recording = false
    private(set) var firstMute: Int?

    mutating func receive(_ state: PocketVideoStatus?, muted: Bool?) {
        guard let state, state.isVideo else { return }
        if state.state == .recording {
            if !recording { firstMute = nil }
            recording = true
            if muted == true && firstMute == nil { firstMute = state.elapsed }
        } else if state.state == .idle {
            recording = false
        }
    }
}
