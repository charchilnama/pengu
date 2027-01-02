import SwiftUI

/// Couple settings card (used on the Couple page): couple mode (two screens = a he-penguin and a she-penguin who visit each other).
struct CoupleSection: View {
    @State private var nameHim = CoupleNames.him()
    @State private var nameHer = CoupleNames.her()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let pet = PetController.shared
            PanelGroup {
                Label("Couple", systemImage: "heart").font(.system(size: 13, weight: .semibold))
                Toggle("Couple mode (he and she visit each other and do couple things)", isOn: Binding(get: { pet.coupleEnabled }, set: { pet.coupleEnabled = $0 }))
                Toggle("Show both penguins when there is only one screen", isOn: Binding(get: { pet.coupleSingleScreen }, set: { pet.coupleSingleScreen = $0 }))
                    .disabled(!pet.coupleEnabled)
                HStack {
                    Text("Visits")
                    Picker("", selection: Binding(get: { pet.coupleFrequency }, set: { pet.coupleFrequency = $0 })) {
                        ForEach(CoupleFrequency.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 230)
                    Spacer()
                }
                HStack {
                    Text("Story scenes")
                    Picker("", selection: Binding(get: { pet.coupleScenes }, set: { pet.coupleScenes = $0 })) {
                        ForEach(CoupleSceneFrequency.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 230)
                    Spacer()
                }
                HStack {
                    Text("Visit length")
                    Picker("", selection: Binding(get: { pet.coupleVisitLength }, set: { pet.coupleVisitLength = $0 })) {
                        ForEach(CoupleVisitLength.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 230)
                    Spacer()
                }
                Toggle("Hammer scenes (cartoon slapstick: she chases him with a giant hammer, he always bounces back)",
                       isOn: Binding(get: { pet.coupleHammer }, set: { pet.coupleHammer = $0 }))
                Toggle("She throws things at him (and sometimes him)", isOn: Binding(get: { pet.coupleThrows }, set: { pet.coupleThrows = $0 }))
                Button("Throw now") { CoupleDirector.shared.throwNow() }.disabled(!pet.isCoupled)
                HStack {
                    Text("Names")
                    TextField("Him", text: $nameHim).textFieldStyle(.roundedBorder).frame(width: 110)
                        .onSubmit { CoupleNames.setHim(nameHim); nameHim = CoupleNames.him() }
                    TextField("Her", text: $nameHer).textFieldStyle(.roundedBorder).frame(width: 110)
                        .onSubmit { CoupleNames.setHer(nameHer); nameHer = CoupleNames.her() }
                    Spacer()
                }
                Text(pet.isCoupled
                     ? "He wears a bow tie (instead of a neck item), she wears a hair bow (instead of a head item). Your other Wardrobe items stay on both."
                     : "Needs couple mode, and either two screens or \"both penguins\" on for one screen.")
                    .font(.system(size: 11.5)).foregroundStyle(.tertiary)
            }
        }
    }
}
