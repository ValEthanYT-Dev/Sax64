import SwiftUI
import AVFoundation

struct HelpView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var registered = false

    private let steps = [
        "Ouvrez cette app au moins une fois après l'installation.",
        "Si l'extension n'est pas détectée, fermez GarageBand puis redémarrez l'iPad.",
        "GarageBand : nouveau morceau > Externe > Extensions Audio Unit > Sax64 AUv3.",
        "Branchez le Launchpad Mini MK3 (adaptateur Lightning vers USB 3 sur iPad Air 3).",
        "Sur le Launchpad, choisissez le mode Drums. Si les pads ne correspondent pas, changez la disposition dans l'instrument ou utilisez MIDI Learn."
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Enregistrement AUv3").font(.title2.bold()).foregroundColor(Theme.accent)
                Label(registered ? "Extension détectée par le système" : "Extension non détectée",
                      systemImage: registered ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundColor(registered ? .green : .orange)
                ForEach(steps.indices, id: \.self) { index in
                    Text("\(index + 1). \(steps[index])")
                }
                HStack {
                    Button("Vérifier à nouveau") { check() }
                    Button("Fermer") { dismiss() }
                }
                .buttonStyle(AccentButtonStyle())
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundColor(.white)
        .background(Theme.background.ignoresSafeArea())
        .onAppear(perform: check)
    }

    private func check() {
        registered = !AVAudioUnitComponentManager.shared()
            .components(matching: Sax64Identifiers.componentDescription).isEmpty
    }
}
