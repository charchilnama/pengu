import SwiftUI

/// General page group: "Sounds" (small synthesized effects). Prefs `pengu.pref.sound*`, applied live (SoundCenter reads them
/// on every sound), with a Reset and a Preview button per category.
struct SoundSettingsSection: View {
    @AppStorage(SoundPrefs.enabledKey) private var enabled = true
    @AppStorage(SoundPrefs.volumeKey) private var volume = SoundPrefs.defaultVolume
    @AppStorage(SoundPrefs.agentKey) private var agent = true
    @AppStorage(SoundPrefs.petKey) private var pet = true
    @AppStorage(SoundPrefs.effectsKey) private var effects = true
    @AppStorage(SoundPrefs.stepsKey) private var steps = false
    @AppStorage(SoundPrefs.quietKey) private var quiet = false
    @AppStorage(SoundPrefs.quietStartKey) private var quietStart = 22
    @AppStorage(SoundPrefs.quietEndKey) private var quietEnd = 7

    var body: some View {
        PanelGroup {
            HStack {
                Label("Sounds", systemImage: "speaker.wave.2").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("Reset to defaults") {
                    SoundPrefs.reset()
                    enabled = true; volume = SoundPrefs.defaultVolume; agent = true; pet = true; effects = true
                    steps = false; quiet = false; quietStart = 22; quietEnd = 7
                }
                .buttonStyle(.link).font(.system(size: 11.5))
            }
            Toggle("Play sounds", isOn: $enabled)
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: $volume, in: 0...1)
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                Text("\(Int((volume * 100).rounded()))%").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
            }
            .disabled(!enabled)
            categoryRow("Agent: finished chime, attention tone, error blip", isOn: $agent, category: .agent)
            categoryRow("Pet: click chirp, love chirp, celebrate pop", isOn: $pet, category: .pet)
            categoryRow("Effects: throw whoosh, landing and wall thuds", isOn: $effects, category: .effects)
            Toggle("Tiny footstep taps while walking", isOn: $steps).disabled(!enabled || !pet)
            Toggle("Quiet hours", isOn: $quiet).disabled(!enabled)
            if quiet {
                HStack(spacing: 8) {
                    Text("From").font(.system(size: 12)).foregroundStyle(.secondary)
                    hourPicker($quietStart)
                    Text("to").font(.system(size: 12)).foregroundStyle(.secondary)
                    hourPicker($quietEnd)
                }
                .disabled(!enabled)
            }
            Text("Small sounds made by Pengu itself, quiet by default. They stay silent while this Mac is muted, while music plays, while Pengu sleeps, and in quiet hours. If \"Dance to music\" is off, Pengu cannot tell that music is playing.")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
        }
    }

    private func categoryRow(_ title: String, isOn: Binding<Bool>, category: SoundCategory) -> some View {
        HStack {
            Toggle(title, isOn: isOn).disabled(!enabled)
            Spacer()
            Button("Preview") { SoundCenter.shared.preview(category) }
                .controlSize(.small)
        }
    }

    private func hourPicker(_ sel: Binding<Int>) -> some View {
        Picker("", selection: sel) {
            ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
        }
        .labelsHidden().frame(width: 84)
    }
}
