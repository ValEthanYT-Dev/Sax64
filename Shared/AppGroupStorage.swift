import Foundation

/// Fichiers partagés entre l'app et l'extension.
final class AppGroupStorage {
    static let shared = AppGroupStorage()

    /// false = l'App Group n'est pas disponible (problème de signature) :
    /// chaque processus utilise alors son propre dossier.
    let isShared: Bool
    private let root: URL
    private let manager = FileManager.default

    var samplesDirectory: URL { root.appendingPathComponent("Samples", isDirectory: true) }
    var presetsDirectory: URL { root.appendingPathComponent("Presets", isDirectory: true) }
    private var currentURL: URL { root.appendingPathComponent("current.json") }

    private init() {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Sax64Identifiers.appGroup) {
            root = url
            isShared = true
        } else {
            root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            isShared = false
        }
        try? manager.createDirectory(at: samplesDirectory, withIntermediateDirectories: true)
        try? manager.createDirectory(at: presetsDirectory, withIntermediateDirectories: true)
    }

    // MARK: Samples

    func sampleURL(_ name: String) -> URL {
        samplesDirectory.appendingPathComponent((name as NSString).lastPathComponent)
    }

    func listSamples() -> [String] {
        let names = (try? manager.contentsOfDirectory(atPath: samplesDirectory.path)) ?? []
        return names.filter { $0.lowercased().hasSuffix(".wav") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Copie un WAV sans écraser un fichier existant ; renvoie le nom final.
    func importSample(from source: URL) throws -> String {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        let base = source.deletingPathExtension().lastPathComponent
        var name = base + ".wav"
        var index = 2
        while manager.fileExists(atPath: sampleURL(name).path) {
            if manager.contentsEqual(atPath: source.path, andPath: sampleURL(name).path) { return name }
            name = "\(base) \(index).wav"
            index += 1
        }
        try manager.copyItem(at: source, to: sampleURL(name))
        return name
    }

    func deleteSample(_ name: String) throws {
        try manager.removeItem(at: sampleURL(name))
    }

    // MARK: Configuration et presets

    func encode(_ config: Sax64Config) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(config)
    }

    func decode(_ data: Data) throws -> Sax64Config {
        try JSONDecoder().decode(Sax64Config.self, from: data).sanitized()
    }

    func loadCurrent() -> Sax64Config {
        guard let data = try? Data(contentsOf: currentURL), let config = try? decode(data) else {
            return Sax64Config()
        }
        return config
    }

    func saveCurrent(_ config: Sax64Config) throws {
        try encode(config).write(to: currentURL, options: .atomic)
    }

    func listPresets() -> [String] {
        let names = (try? manager.contentsOfDirectory(atPath: presetsDirectory.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
    }

    private func presetURL(_ name: String) -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "-")
        return presetsDirectory.appendingPathComponent(safe + ".json")
    }

    func savePreset(_ name: String, config: Sax64Config) throws {
        try encode(config).write(to: presetURL(name), options: .atomic)
    }

    func loadPreset(_ name: String) throws -> Sax64Config {
        try decode(Data(contentsOf: presetURL(name)))
    }

    func deletePreset(_ name: String) throws {
        try manager.removeItem(at: presetURL(name))
    }

    /// Fichier temporaire destiné à la feuille « Exporter ».
    func temporaryExport(_ config: Sax64Config) throws -> URL {
        let url = manager.temporaryDirectory.appendingPathComponent("Sax64-config.json")
        try encode(config).write(to: url, options: .atomic)
        return url
    }
}
