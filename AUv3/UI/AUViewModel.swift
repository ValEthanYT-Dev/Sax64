import SwiftUI

final class AUViewModel: ObservableObject {
    @Published private(set) var config: Sax64Config
    @Published private(set) var activeMask: UInt64 = 0
    @Published var selectedPad = 0 {
        didSet { if oldValue != selectedPad { cancelLearn() } }
    }
    @Published private(set) var learningPad: Int?
    @Published var message: String

    let audioUnit: Sax64AudioUnit
    private var timer: Timer?
    private var ticks = 0

    init(audioUnit: Sax64AudioUnit) {
        self.audioUnit = audioUnit
        config = audioUnit.config
        message = AppGroupStorage.shared.isShared ? "" : "App Group indisponible : vérifiez la signature"
        audioUnit.onConfigChange = { [weak self] in
            guard let self = self else { return }
            self.config = self.audioUnit.config
        }
        audioUnit.onMessage = { [weak self] in self?.message = $0 }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    deinit { timer?.invalidate() }

    var pad: PadConfig { config.pads[selectedPad] }

    private func tick() {
        let mask = audioUnit.activeMask
        if mask != activeMask { activeMask = mask }
        if let target = learningPad, audioUnit.pollLearn(pad: target) {
            learningPad = nil
            config = audioUnit.config
            message = "Note \(config.pads[target].note) apprise"
        }
        ticks += 1
        if ticks % 30 == 0 { audioUnit.collectGarbage() }
    }

    func padDown(_ index: Int) {
        selectedPad = index
        audioUnit.trigger(index)
    }

    func padUp(_ index: Int) { audioUnit.releasePad(index) }

    func toggleLearn() {
        if learningPad != nil {
            cancelLearn()
        } else {
            learningPad = selectedPad
            audioUnit.armLearn(true)
            message = "Appuyez sur un pad du Launchpad…"
        }
    }

    private func cancelLearn() {
        guard learningPad != nil else { return }
        learningPad = nil
        audioUnit.armLearn(false)
        message = ""
    }

    /// Liaison SwiftUI vers un réglage du pad sélectionné.
    func binding<Value>(_ keyPath: WritableKeyPath<PadConfig, Value>) -> Binding<Value> {
        Binding(
            get: { self.pad[keyPath: keyPath] },
            set: { value in
                self.audioUnit.updatePad(self.selectedPad) { $0[keyPath: keyPath] = value }
                self.config = self.audioUnit.config
            })
    }

    func importConfig(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            audioUnit.replace(with: try AppGroupStorage.shared.decode(Data(contentsOf: url)), persist: true)
            message = "Configuration importée"
        } catch {
            message = "JSON invalide : \(error.localizedDescription)"
        }
    }

    func loadPreset(_ name: String) {
        do {
            audioUnit.replace(with: try AppGroupStorage.shared.loadPreset(name), persist: true)
            message = "Preset « \(name) » chargé"
        } catch {
            message = "Preset illisible : \(error.localizedDescription)"
        }
    }

    func savePreset() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let name = "Preset " + formatter.string(from: Date())
        do {
            try AppGroupStorage.shared.savePreset(name, config: audioUnit.config)
            message = "« \(name) » enregistré"
        } catch {
            message = error.localizedDescription
        }
    }

    func exportURL() -> URL? {
        do { return try AppGroupStorage.shared.temporaryExport(audioUnit.config) }
        catch { message = error.localizedDescription; return nil }
    }
}
