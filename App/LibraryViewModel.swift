import Foundation

final class LibraryViewModel: ObservableObject {
    @Published var samples: [String] = []
    @Published var presets: [String] = []
    @Published var message = ""
    let storage = AppGroupStorage.shared

    func refresh() {
        samples = storage.listSamples()
        presets = storage.listPresets()
    }

    private func perform(_ success: String, _ action: () throws -> Void) {
        do { try action(); message = success }
        catch { message = error.localizedDescription }
        refresh()
    }

    func importSamples(_ urls: [URL]) {
        var count = 0
        for url in urls where (try? storage.importSample(from: url)) != nil { count += 1 }
        message = "\(count) fichier(s) importé(s) sur \(urls.count)"
        refresh()
    }

    func importPreset(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.deletingPathExtension().lastPathComponent
        perform("Preset « \(name) » importé") {
            try storage.savePreset(name, config: storage.decode(Data(contentsOf: url)))
        }
    }

    func deleteSample(_ name: String) {
        perform("\(name) supprimé") { try storage.deleteSample(name) }
    }

    func savePreset(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { message = "Donnez un nom au preset"; return }
        perform("Preset « \(trimmed) » enregistré") {
            try storage.savePreset(trimmed, config: storage.loadCurrent())
        }
    }

    func activatePreset(_ name: String) {
        perform("« \(name) » sera chargé à la prochaine ouverture de l'instrument") {
            try storage.saveCurrent(storage.loadPreset(name))
        }
    }

    func deletePreset(_ name: String) {
        perform("Preset supprimé") { try storage.deletePreset(name) }
    }
}
