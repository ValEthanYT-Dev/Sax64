import SwiftUI

struct ContentView: View {
    @StateObject private var library = LibraryViewModel()
    @State private var request: DocumentPicker.Request?
    @State private var showHelp = false
    @State private var presetName = ""
    @State private var sampleToDelete: String?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Sax64").font(.largeTitle.bold()).foregroundColor(Theme.accent)
                Spacer()
                Button("Aide AUv3") { showHelp = true }.buttonStyle(AccentButtonStyle())
            }
            if !library.storage.isShared {
                Text("App Group indisponible : l'instrument ne verra pas ces fichiers. Vérifiez la signature.")
                    .foregroundColor(.orange)
            }
            HStack(alignment: .top, spacing: 14) {
                sampleList
                presetList
            }
            Text(library.message).font(.footnote).foregroundColor(Theme.accent)
        }
        .padding(20)
        .foregroundColor(.white)
        .background(Theme.background.ignoresSafeArea())
        .onAppear(perform: library.refresh)
        .onChange(of: phase) { if $0 == .active { library.refresh() } }
        .sheet(isPresented: $showHelp) { HelpView() }
        .background(
            // Deux .sheet sur la même vue se gênent sous iPadOS 15.
            Color.clear.sheet(item: $request) { current in
                DocumentPicker(request: current) { urls in
                    switch current {
                    case .importWAV: library.importSamples(urls)
                    case .importJSON: if let url = urls.first { library.importPreset(url) }
                    case .export: break
                    }
                }
            })
        .confirmationDialog("Supprimer ce sample ?",
                            isPresented: Binding(get: { sampleToDelete != nil },
                                                 set: { if !$0 { sampleToDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let name = sampleToDelete { library.deleteSample(name) }
            }
        }
    }

    private var sampleList: some View {
        panel("Fichiers WAV (\(library.samples.count))") {
            Button("Importer des WAV") { request = .importWAV }.buttonStyle(AccentButtonStyle())
        } rows: {
            ForEach(library.samples, id: \.self) { name in
                HStack {
                    Text(name).lineLimit(1)
                    Spacer()
                    Button { sampleToDelete = name } label: { Image(systemName: "trash") }
                        .foregroundColor(Theme.accent)
                }
            }
        }
    }

    private var presetList: some View {
        panel("Presets (\(library.presets.count))") {
            HStack {
                TextField("Nom du preset", text: $presetName)
                    .textFieldStyle(.roundedBorder)
                Button("Enregistrer") { library.savePreset(presetName); presetName = "" }
                Button("Importer JSON") { request = .importJSON }
            }
            .buttonStyle(AccentButtonStyle())
        } rows: {
            ForEach(library.presets, id: \.self) { name in
                HStack {
                    Text(name).lineLimit(1)
                    Spacer()
                    Button("Activer") { library.activatePreset(name) }
                    Button { library.deletePreset(name) } label: { Image(systemName: "trash") }
                }
                .foregroundColor(Theme.accent)
            }
        }
    }

    private func panel<Header: View, Rows: View>(_ title: String,
                                                 @ViewBuilder header: () -> Header,
                                                 @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            header()
            ScrollView {
                LazyVStack(spacing: 10) { rows() }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.panel)
        .cornerRadius(12)
    }
}
