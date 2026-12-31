import AVFoundation
import CoreAudioKit

final class Sax64AudioUnit: AUAudioUnit {
    private static let maximumSecondsPerSample = 30.0
    private static let memoryBudget = 220 * 1024 * 1024
    private static let stateKey = "sax64Config"

    private let adapter = DSPKernelAdapter()
    private let storage = AppGroupStorage.shared
    private var outputBus: AUAudioUnitBus!
    private var outputBusArray: AUAudioUnitBusArray!
    private var tree: AUParameterTree!

    private let lock = NSRecursiveLock()           // jamais pris par le thread audio
    private let loadQueue = DispatchQueue(label: "sax64.load", qos: .userInitiated)
    private var currentConfig: Sax64Config
    private var loadedFiles = [String?](repeating: nil, count: 64) // loadQueue uniquement
    private var loadedBytes = [Int](repeating: 0, count: 64)       // loadQueue uniquement
    private var pendingSave: DispatchWorkItem?

    /// Appelés sur le thread principal.
    var onConfigChange: (() -> Void)?
    var onMessage: ((String) -> Void)?

    var config: Sax64Config {
        lock.lock(); defer { lock.unlock() }
        return currentConfig
    }

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        currentConfig = AppGroupStorage.shared.loadCurrent()
        try super.init(componentDescription: componentDescription, options: options)

        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        outputBus = try AUAudioUnitBus(format: format)
        outputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outputBus])
        maximumFramesToRender = 4096
        buildParameterTree()
        applyToEngine(currentConfig)
    }

    private func buildParameterTree() {
        let master = AUParameterTree.createParameter(
            withIdentifier: "masterGain", name: "Volume général", address: 0,
            min: 0, max: 1.5, unit: .linearGain, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil)
        master.value = currentConfig.masterGain
        tree = AUParameterTree.createTree(withChildren: [master])
        let engine = adapter
        tree.implementorValueObserver = { _, value in engine.masterGain = value }
        tree.implementorValueProvider = { _ in engine.masterGain }
    }

    // MARK: AUAudioUnit

    override var outputBusses: AUAudioUnitBusArray { outputBusArray }
    override var channelCapabilities: [NSNumber]? { [0, 2] }
    override var virtualMIDICableCount: Int { 1 }
    override var internalRenderBlock: AUInternalRenderBlock { adapter.internalRenderBlock() }

    override var parameterTree: AUParameterTree? {
        get { tree }
        set { /* arbre fixe */ }
    }

    override func allocateRenderResources() throws {
        try super.allocateRenderResources()
        adapter.prepare(withSampleRate: outputBus.format.sampleRate, maximumFrames: maximumFramesToRender)
    }

    override func deallocateRenderResources() {
        super.deallocateRenderResources()
        adapter.releaseResources()
    }

    /// La configuration est enregistrée dans le projet GarageBand.
    override var fullState: [String: Any]? {
        get {
            var state = super.fullState ?? [:]
            var snapshot = config
            snapshot.masterGain = adapter.masterGain
            state[Self.stateKey] = try? storage.encode(snapshot)
            return state
        }
        set {
            super.fullState = newValue
            guard let data = newValue?[Self.stateKey] as? Data,
                  let restored = try? storage.decode(data) else { return }
            replace(with: restored, persist: false)
        }
    }

    // MARK: Actions de l'interface (thread principal)

    var activeMask: UInt64 { adapter.activeMask }
    func trigger(_ pad: Int) { adapter.triggerPad(pad, velocity: 127) }
    func releasePad(_ pad: Int) { adapter.releasePad(pad) }
    func stopAll() { adapter.stopAll() }
    func armLearn(_ armed: Bool) { adapter.armLearn(armed) }
    func collectGarbage() { adapter.collectGarbage() }

    /// Renvoie true quand une note vient d'être apprise pour ce pad.
    func pollLearn(pad: Int) -> Bool {
        let received = adapter.takeLearnedNote()
        guard received >= 0 else { return false }
        mutate { config in
            let note = min(max(received - 12 * config.octaveOffset, 0), 127)
            let previous = config.pads[pad].note
            // La note est unique : l'ancien propriétaire récupère celle de ce pad.
            for index in config.pads.indices where config.pads[index].note == note {
                config.pads[index].note = previous
            }
            config.pads[pad].note = note
        }
        return true
    }

    func updatePad(_ index: Int, _ change: (inout PadConfig) -> Void) {
        mutate { change(&$0.pads[index]) }
    }

    func setOctaveOffset(_ value: Int) { mutate { $0.octaveOffset = value } }

    func setMasterGain(_ value: Float) {
        tree.parameter(withAddress: 0)?.value = value
        mutate { $0.masterGain = value }
    }

    func applyLayout(_ layout: NoteLayout) {
        mutate { config in
            for index in config.pads.indices { config.pads[index].note = layout.note(for: index) }
        }
    }

    /// Copie les WAV puis les place sur les pads libres à partir de `start`.
    func importSamples(_ urls: [URL], startingAt start: Int) {
        let sorted = urls.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        var names: [String] = []
        var failures = 0
        for url in sorted {
            do { names.append(try storage.importSample(from: url)) } catch { failures += 1 }
        }
        var placed = 0
        mutate { config in
            var queue = names[...]
            // Un seul fichier : il remplace le pad sélectionné.
            if names.count == 1, let name = queue.popFirst() {
                Self.assign(name, to: &config.pads[start])
                placed = 1
                return
            }
            for step in 0..<64 {
                let index = (start + step) % 64
                guard config.pads[index].file == nil, let name = queue.popFirst() else { continue }
                Self.assign(name, to: &config.pads[index])
                placed += 1
            }
        }
        report("\(placed) sample(s) assigné(s), \(names.count - placed) sans pad libre, \(failures) échec(s)")
    }

    private static func assign(_ name: String, to pad: inout PadConfig) {
        pad.file = name
        pad.name = (name as NSString).deletingPathExtension
        pad.trimStart = 0
        pad.trimEnd = 1
    }

    func replace(with config: Sax64Config, persist: Bool) {
        lock.lock()
        currentConfig = config.sanitized()
        let snapshot = currentConfig
        lock.unlock()
        tree.parameter(withAddress: 0)?.value = snapshot.masterGain
        applyToEngine(snapshot)
        if persist { scheduleSave() }
        notifyChange()
    }

    // MARK: Interne

    private func mutate(_ change: (inout Sax64Config) -> Void) {
        lock.lock()
        change(&currentConfig)
        currentConfig = currentConfig.sanitized()
        let snapshot = currentConfig
        lock.unlock()
        applyToEngine(snapshot)
        scheduleSave()
        notifyChange()
    }

    private func applyToEngine(_ config: Sax64Config) {
        for note in 0..<128 { adapter.mapNote(note, toPad: -1) }
        for (index, pad) in config.pads.enumerated() {
            adapter.mapNote(pad.note, toPad: index)
            adapter.setParameters(pad: index, mode: pad.mode.rawValue, choke: pad.chokeGroup,
                                        gain: pad.gain, trimStart: pad.trimStart, trimEnd: pad.trimEnd)
        }
        adapter.setOctaveOffset(config.octaveOffset)
        adapter.masterGain = config.masterGain
        loadQueue.async { [weak self] in self?.loadChangedSamples() }
    }

    private func loadChangedSamples() {
        let pads = config.pads
        for index in 0..<64 where pads[index].file != loadedFiles[index] {
            adapter.clearSample(pad: index)
            loadedBytes[index] = 0
            loadedFiles[index] = pads[index].file
            guard let name = pads[index].file else { continue }
            do {
                try load(name, into: index)
            } catch {
                loadedFiles[index] = nil // nouvel essai au prochain changement
                report("\(name) : \(error.localizedDescription)")
            }
        }
    }

    private func load(_ name: String, into pad: Int) throws {
        let file = try AVAudioFile(forReading: storage.sampleURL(name))
        let format = file.processingFormat // Float32 non entrelacé
        let limit = AVAudioFramePosition(Self.maximumSecondsPerSample * format.sampleRate)
        let count = AVAudioFrameCount(max(0, min(file.length, limit)))
        guard count > 1, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else {
            throw LoadError.empty
        }
        let channels = min(Int(format.channelCount), 2)
        let bytes = Int(count) * channels * MemoryLayout<Float>.size
        guard loadedBytes.reduce(0, +) + bytes <= Self.memoryBudget else { throw LoadError.memory }
        try file.read(into: buffer, frameCount: count)
        guard let data = buffer.floatChannelData else { throw LoadError.empty }
        adapter.setSample(pad: pad, left: data[0], right: channels > 1 ? data[1] : nil,
                                frames: Int(buffer.frameLength), sampleRate: format.sampleRate)
        loadedBytes[pad] = bytes
    }

    private enum LoadError: LocalizedError {
        case empty, memory
        var errorDescription: String? {
            switch self {
            case .empty: return "fichier vide ou illisible"
            case .memory: return "limite mémoire atteinte (220 Mo)"
            }
        }
    }

    private func scheduleSave() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.pendingSave?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                do { try self.storage.saveCurrent(self.config) }
                catch { self.report("Sauvegarde impossible : \(error.localizedDescription)") }
            }
            self.pendingSave = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
    }

    private func notifyChange() {
        DispatchQueue.main.async { [weak self] in self?.onConfigChange?() }
    }

    private func report(_ message: String) {
        DispatchQueue.main.async { [weak self] in self?.onMessage?(message) }
    }
}
