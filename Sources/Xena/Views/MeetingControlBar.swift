import SwiftUI

struct MeetingControlBar: View {
    let meeting: MeetingViewModel
    let close: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if meeting.status == .completed {
                Label("Recording ended", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
            } else {
                Label(MeetingPreferences.audioLabel, systemImage: "mic").foregroundStyle(.secondary)
            }
            Spacer()
            switch meeting.status {
            case .idle:
                Button("Cancel", action: close)
                Button("Start recording") { Task { await meeting.startMeeting() } }.buttonStyle(.borderedProminent)
            case .active, .paused:
                MeetingPauseButton(meeting: meeting)
                Button("Stop", systemImage: "stop.fill") { Task { await meeting.stopMeeting() } }
                    .buttonStyle(.borderedProminent).tint(.red)
            case .starting, .stopping:
                SwiftUI.ProgressView().controlSize(.small)
            case .completed:
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
        }.controlSize(.large).frame(height: 34)
    }
}

struct MeetingPauseButton: View {
    let meeting: MeetingViewModel

    var body: some View {
        if meeting.status == .paused {
            Button("Resume", systemImage: "play.fill") { Task { await meeting.resumeMeeting() } }
        } else {
            Button("Pause", systemImage: "pause.fill") { Task { await meeting.pauseMeeting() } }
        }
    }
}
