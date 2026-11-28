import SwiftUI

// Panel sections for the pet customisation settings (size, behaviour, effects, window, quality).
// Every control writes `PenguSettings.prefs`, which saves it and applies it live to the desktop pet.
// The panel's own preview stage is not affected by the size setting.

/// A titled settings group with a "Reset to defaults" button for its section.
private struct SettingsSection<Content: View>: View {
    let title: String
    let symbol: String
    var caption: String?
    let section: PetPrefs.Section
    @ObservedObject var settings: PenguSettings
    @ViewBuilder var content: Content

    var body: some View {
        PanelGroup {
            HStack {
                Label(title, systemImage: symbol).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("Reset to defaults") { settings.reset(section) }
                    .buttonStyle(.link).font(.system(size: 11.5))
            }
            content
            if let caption {
                Text(caption).font(.system(size: 11.5)).foregroundStyle(.tertiary)
            }
        }
    }
}

private struct SliderRow: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 5

    var body: some View {
        HStack(spacing: 10) {
            Text(title).frame(width: 110, alignment: .leading)
            Slider(value: $value, in: range, step: step)
            Text(valueText).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
        }
    }
}

private struct ChoiceRow<T: Hashable & CaseIterable>: View where T.AllCases: RandomAccessCollection {
    let title: String
    @Binding var selection: T
    let label: (T) -> String

    var body: some View {
        HStack {
            Text(title).frame(width: 110, alignment: .leading)
            Picker("", selection: $selection) {
                ForEach(Array(T.allCases), id: \.self) { Text(label($0)).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 320)
            Spacer()
        }
    }
}

struct PetSizeSection: View {
    @ObservedObject private var settings = PenguSettings.shared
    private static let presets: [(String, Double)] = [("Small", 75), ("Normal", 100), ("Large", 130)]

    var body: some View {
        let p = settings.prefs
        SettingsSection(title: "Size", symbol: "arrow.up.left.and.arrow.down.right", caption: "Pengu resizes around its feet and stays on the floor and inside the screen. Falls, throws and walking scale with the size.", section: .size, settings: settings) {
            SliderRow(title: "Pet size", valueText: "\(Int(p.sizePercent)) %", value: $settings.prefs.sizePercent, range: PetPrefs.sizeRange)
            HStack(spacing: 8) {
                ForEach(Self.presets, id: \.0) { name, v in
                    Button(name) { settings.prefs.sizePercent = v }
                        .buttonStyle(.bordered).tint(p.sizePercent == v ? .accentColor : nil)
                }
                Spacer()
                Text("\(Int(PetGeometry.panelSize.width * p.scale)) x \(Int(PetGeometry.panelSize.height * p.scale)) pt window")
                    .font(.system(size: 11.5)).foregroundStyle(.tertiary)
            }
        }
    }
}

struct PetBehaviourSection: View {
    @ObservedObject private var settings = PenguSettings.shared

    var body: some View {
        let p = settings.prefs
        SettingsSection(title: "Behaviour", symbol: "figure.walk", caption: "Calm roams less, sits more and dozes off sooner; Lively walks and hops more and stays up longer. Idle reactions are the random stretch, head scratch, love and wink (about one every 40 to 90 s on Normal), and also the late-night tired look and the welcome-back stretch or wink. React to agent activity makes Pengu type or think while an agent works, wait when it needs you, celebrate a long finished task, and look surprised or shiver at failures (never while dragged, flying or asleep; Reduce motion keeps only the waiting look).", section: .behaviour, settings: settings) {
            SliderRow(title: "Walking speed", valueText: "\(Int(p.walkSpeedPercent)) %", value: $settings.prefs.walkSpeedPercent, range: PetPrefs.speedRange)
            ChoiceRow(title: "Activity level", selection: $settings.prefs.activity) { $0.label }
            ChoiceRow(title: "Idle reactions", selection: $settings.prefs.idleReactions) { $0.label }
            Toggle("React to agent activity", isOn: $settings.prefs.reactToAgents)
        }
    }
}

struct PetEffectsSection: View {
    @ObservedObject private var settings = PenguSettings.shared

    var body: some View {
        SettingsSection(title: "Effects", symbol: "sparkles", caption: "Reduce motion switches off the big scenes and the throw and dizzy overlays; a simple squash and landing stay. The previews on the Reactions page always play.", section: .effects, settings: settings) {
            Toggle("Fall scenes (parachute, plane, hat, cape on drops)", isOn: $settings.prefs.fallScenes)
            Toggle("Throw and drag effects", isOn: $settings.prefs.throwEffects)
            Toggle("Reduce motion", isOn: $settings.prefs.reduceMotion)
        }
    }
}

struct PetWindowSection: View {
    @ObservedObject private var settings = PenguSettings.shared

    var body: some View {
        SettingsSection(title: "Window", symbol: "macwindow", caption: "Always on top keeps Pengu above other windows. Turn Show on all desktops off to keep it on the desktop it is on.", section: .window, settings: settings) {
            Toggle("Always on top", isOn: $settings.prefs.alwaysOnTop)
            Toggle("Show on all desktops (Spaces)", isOn: $settings.prefs.allSpaces)
        }
    }
}

struct PetQualitySection: View {
    @ObservedObject private var settings = PenguSettings.shared

    var body: some View {
        SettingsSection(title: "Quality", symbol: "gauge.with.dots.needle.33percent", caption: "Fur detail. Auto follows the pet size; Low is lighter on older Macs; High always draws the full fur.", section: .quality, settings: settings) {
            ChoiceRow(title: "Fur quality", selection: $settings.prefs.furQuality) { $0.label }
        }
    }
}
