import SwiftUI

struct PetPage: View {
    /// Wired by PanelRoot to switch to the Couple page (nil = the note is shown without a button).
    var onOpenCouple: (() -> Void)? = nil
    @ObservedObject private var settings = PenguSettings.shared
    @AppStorage("pengu.panel.petTab") private var tab = Tab.behaviour.rawValue

    enum Tab: String, CaseIterable, Identifiable {
        case behaviour = "Behaviour", size = "Size", wardrobe = "Wardrobe", actions = "Quick actions"
        var id: String { rawValue }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let pet = PetController.shared
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(title: "Pet", subtitle: "How Pengu behaves on your desktop.")
                    statusStrip(pet)
                    Picker("", selection: $tab) {
                        ForEach(Tab.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    switch Tab(rawValue: tab) ?? .behaviour {
                    case .behaviour: behaviour(pet)
                    case .size: PetSizeSection()
                    case .wardrobe: OutfitSection()
                    case .actions: quickActions(pet)
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "heart").foregroundStyle(.secondary)
                        Text("Couple settings live on the Couple page.").font(.system(size: 12)).foregroundStyle(.secondary)
                        if let onOpenCouple { Button("Open Couple page", action: onOpenCouple).buttonStyle(.link) }
                    }
                }
                .padding(22)
            }
        }
    }

    private func statusStrip(_ pet: PetController) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(pet.panelPets.enumerated()), id: \.offset) { _, p in
                PetStatusChip(name: panelPetName(p), screen: p.panelScreenName, state: panelPetState(p))
            }
            Spacer()
        }
    }

    @ViewBuilder private func behaviour(_ pet: PetController) -> some View {
        PanelGroup {
            Toggle("Show Pengu on the desktop", isOn: Binding(get: { pet.isVisible }, set: { pet.setVisible($0) }))
            Toggle("Roam around (walk along the bottom of the screen)", isOn: Binding(get: { pet.roamingEnabled }, set: { pet.roamingEnabled = $0 }))
            Toggle("A penguin on every screen (when more than one display is connected)", isOn: Binding(get: { pet.perScreenEnabled }, set: { pet.perScreenEnabled = $0 }))
            HStack {
                Text("Fall asleep")
                Picker("", selection: $settings.sleepAfterMinutes) {
                    ForEach(PenguSettings.sleepChoices, id: \.minutes) { Text($0.label).tag($0.minutes) }
                }
                .labelsHidden().frame(width: 190)
                Spacer()
            }
            Text("Takes effect the next time Pengu wakes up. Pengu only dozes off when you are not near it.")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
        }
        PetBehaviourSection()
    }

    private func quickActions(_ pet: PetController) -> some View {
        PanelGroup {
            Label("Quick actions", systemImage: "bolt").font(.system(size: 13, weight: .semibold))
            HStack {
                Button(pet.isSleeping ? "Wake up" : "Put to sleep") { pet.isSleeping ? pet.wakeUp() : pet.sleepNow() }
                Button("Stretch") { pet.playReaction(named: "stretch") }
                Button("Celebrate") { pet.playReaction(named: "celebrate") }
                Spacer()
            }
            Text("Click Pengu to open the agent card, drag it to move it around, click it a few times fast to make it dizzy.")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
        }
    }
}
