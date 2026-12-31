import Foundation
import AudioToolbox

enum Sax64Identifiers {
    static let appGroup = "group.com.local.sax64"
    static let componentDescription = AudioComponentDescription(
        componentType: kAudioUnitType_MusicDevice,   // 'aumu'
        componentSubType: fourCC("sx64"),
        componentManufacturer: fourCC("Lcal"),
        componentFlags: 0,
        componentFlagsMask: 0)

    static func fourCC(_ text: String) -> OSType {
        text.utf8.reduce(0) { ($0 << 8) | OSType($1) }
    }
}

enum PlayMode: Int, Codable, CaseIterable, Identifiable {
    case oneShot = 0, gate = 1, loop = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .oneShot: return "One-Shot"
        case .gate: return "Gate"
        case .loop: return "Loop"
        }
    }
}

/// Disposition des notes envoyées par le contrôleur. Pad 0 = en bas à gauche.
enum NoteLayout: String, CaseIterable, Identifiable {
    case drumRack, linear, programmer
    var id: String { rawValue }
    var label: String {
        switch self {
        case .drumRack: return "Drum Rack (36-99, 4 blocs 4x4)"
        case .linear: return "Linéaire (36-99, ligne par ligne)"
        case .programmer: return "Programmer mode (11-88)"
        }
    }
    func note(for pad: Int) -> Int {
        let row = pad / 8, column = pad % 8
        switch self {
        case .linear: return 36 + pad
        case .programmer: return (row + 1) * 10 + column + 1
        case .drumRack:
            let base = 36 + (column / 4) * 32 + (row / 4) * 16
            return base + (row % 4) * 4 + column % 4
        }
    }
}

struct PadConfig: Codable, Equatable {
    var file: String?
    var name: String = ""
    var mode: PlayMode = .oneShot
    var chokeGroup: Int = 0
    var gain: Float = 1
    var trimStart: Float = 0
    var trimEnd: Float = 1
    var note: Int = 36
}

struct Sax64Config: Codable, Equatable {
    var version: Int = 1
    var pads: [PadConfig] = (0..<64).map { PadConfig(note: NoteLayout.drumRack.note(for: $0)) }
    var octaveOffset: Int = 0
    var masterGain: Float = 0.8

    /// Corrige un fichier importé (nombre de pads, bornes, noms de fichiers).
    func sanitized() -> Sax64Config {
        var result = self
        let defaults = Sax64Config().pads
        result.pads = (0..<64).map { index in
            var pad = index < pads.count ? pads[index] : defaults[index]
            pad.file = pad.file.map { ($0 as NSString).lastPathComponent }
            pad.chokeGroup = min(max(pad.chokeGroup, 0), 8)
            pad.gain = min(max(pad.gain, 0), 2)
            pad.trimStart = min(max(pad.trimStart, 0), 0.99)
            pad.trimEnd = min(max(pad.trimEnd, pad.trimStart + 0.01), 1)
            pad.note = min(max(pad.note, 0), 127)
            return pad
        }
        result.octaveOffset = min(max(octaveOffset, -4), 4)
        result.masterGain = min(max(masterGain, 0), 1.5)
        return result
    }
}
