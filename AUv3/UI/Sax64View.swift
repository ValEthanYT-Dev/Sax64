import SwiftUI

struct Sax64View: View {
    @StateObject private var model: AUViewModel
    @State private var request: DocumentPicker.Request?

    init(model: @autoclosure @escaping () -> AUViewModel) {
        _model = StateObject(wrappedValue: model())
    }

    var body: some View {
        VStack(spacing: 8) {
            toolbar
            HStack(alignment: .top, spacing: 10) {
                PadGridView(pads: model.config.pads, activeMask: model.activeMask,
                            selectedPad: model.selectedPad,
                            onDown: model.padDown, onUp: model.padUp)
                inspector.frame(width: 260)
            }
            Text(model.message)
                .font(.caption)
                .foregroundColor(Theme.accent)
                .lineLimit(2)
        }
        .padding(10)
        .background(Theme.background.ignoresSafeArea())
        .foregroundColor(.white)
        .accentColor(Theme.accent)
        .sheet(item: $request) { current in
            DocumentPicker(request: current) { urls in
                switch current {
                case .importWAV: model.audioUnit.importSamples(urls, startingAt: model.selectedPad)
                case .importJSON: if let url = urls.first { model.importConfig(url) }
                case .export: model.message = "Configuration exportée"
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Text("Sax64").font(.title3.bold()).foregroundColor(Theme.accent)
            Spacer()
            Button("Import WAV") { request = .importWAV }
            Button("Import JSON") { request = .importJSON }
            Button("Export JSON") { if let url = model.exportURL() { request = .export(url) } }
            Menu("Presets") {
                Button("Enregistrer le réglage actuel") { model.savePreset() }
                ForEach(AppGroupStorage.shared.listPresets(), id: \.self) { name in
                    Button(name) { model.loadPreset(name) }
                }
            }
            Button("Stop All") { model.audioUnit.stopAll() }
                .buttonStyle(AccentButtonStyle(color: .red, foreground: .white))
        }
        .buttonStyle(AccentButtonStyle())
    }

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Pad \(model.selectedPad + 1) · note \(model.pad.note)").font(.headline)
                Text(model.pad.file ?? "Aucun sample").font(.caption).lineLimit(2)

                Picker("Mode", selection: model.binding(\.mode)) {
                    ForEach(PlayMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .background(Color.white.opacity(0.25).cornerRadius(8))

                Stepper(model.pad.chokeGroup == 0 ? "Choke : aucun" : "Choke : groupe \(model.pad.chokeGroup)",
                        value: model.binding(\.chokeGroup), in: 0...8)

                slider("Volume", model.binding(\.gain), 0...2)
                slider("Début", model.binding(\.trimStart), 0...0.99)
                slider("Fin", model.binding(\.trimEnd), 0.01...1)

                HStack {
                    Button(model.learningPad == nil ? "MIDI Learn" : "Annuler") { model.toggleLearn() }
                    Button("Vider") {
                        model.audioUnit.updatePad(model.selectedPad) { $0.file = nil; $0.name = "" }
                    }
                }
                .buttonStyle(AccentButtonStyle())

                Divider().background(Color.white)

                slider("Volume général",
                       Binding(get: { model.config.masterGain },
                               set: { model.audioUnit.setMasterGain($0) }), 0...1.5)
                Stepper("Octave : \(model.config.octaveOffset)",
                        value: Binding(get: { model.config.octaveOffset },
                                       set: { model.audioUnit.setOctaveOffset($0) }), in: -4...4)
                Menu("Disposition des notes") {
                    ForEach(NoteLayout.allCases) { layout in
                        Button(layout.label) { model.audioUnit.applyLayout(layout) }
                    }
                }
                .buttonStyle(AccentButtonStyle())
            }
            .padding(10)
        }
        .background(Theme.panel)
        .cornerRadius(10)
    }

    private func slider(_ title: String, _ value: Binding<Float>, _ range: ClosedRange<Float>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(title) : \(Int((value.wrappedValue * 100).rounded())) %").font(.caption)
            Slider(value: value, in: range).accentColor(Theme.accent)
        }
    }
}
