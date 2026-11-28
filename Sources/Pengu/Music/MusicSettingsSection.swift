import SwiftUI

/// General page group: "Music" (dance to music) switches and a status line.
struct MusicSettingsSection: View {
    @AppStorage(MusicPrefs.danceKey) private var dance = true
    @AppStorage(MusicPrefs.anyAudioKey) private var anyAudio = false
    @AppStorage(MusicPrefs.beatKey) private var beat = true
    @AppStorage(MusicPrefs.grooveKey) private var groove = true
    @ObservedObject private var watcher = MusicWatcher.shared
    @ObservedObject private var beatListener = BeatListener.shared

    var body: some View {
        PanelGroup {
            Label("Music", systemImage: "music.note").font(.system(size: 13, weight: .semibold))
            Toggle("Dance to music", isOn: $dance)
            Toggle("Dance to the beat", isOn: $beat)
                .disabled(!dance)
            Toggle("Groove while walking and resting", isOn: $groove)
                .disabled(!dance)
            HStack(spacing: 6) {
                Image(systemName: "metronome").foregroundStyle(.secondary)
                Text(beatListener.statusText).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Toggle("Also dance to any audio (browser, video, other players)", isOn: $anyAudio)
                .disabled(!dance)
            HStack(spacing: 6) {
                Image(systemName: "waveform").foregroundStyle(.secondary)
                Text(watcher.statusText).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Text("Pengu listens for Music and Spotify play / pause notices (no permission needed). \"Any audio\" only checks whether this Mac's sound output is in use, so a silent call or video can also make Pengu dance. \"Dance to the beat\" listens to this Mac's sound output (macOS asks once; no screen recording or microphone) only while music plays, analyses it live to find the tempo, and never records or sends it anywhere. Without it Pengu uses the simple dance. \"Groove\" lets him bob and sway to the music while he walks, sits or pauses (and walk a little more eagerly); it is much smaller with Reduce motion.")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
        }
    }
}
