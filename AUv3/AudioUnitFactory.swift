import CoreAudioKit
import SwiftUI

/// Classe principale de l'extension : crée l'Audio Unit et héberge sa vue.
public final class AudioUnitFactory: AUViewController, AUAudioUnitFactory {
    private var audioUnit: Sax64AudioUnit?
    private var hosting: UIViewController?

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0, green: 0, blue: 127 / 255, alpha: 1)
        preferredContentSize = CGSize(width: 900, height: 600)
        connectInterface()
    }

    public func createAudioUnit(with componentDescription: AudioComponentDescription) throws -> AUAudioUnit {
        let unit = try Sax64AudioUnit(componentDescription: componentDescription, options: [])
        // Peut être appelé hors du thread principal.
        DispatchQueue.main.async { [weak self] in
            self?.audioUnit = unit
            self?.connectInterface()
        }
        return unit
    }

    private func connectInterface() {
        guard isViewLoaded, hosting == nil, let unit = audioUnit else { return }
        let controller = UIHostingController(rootView: Sax64View(model: AUViewModel(audioUnit: unit)))
        addChild(controller)
        controller.view.frame = view.bounds
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controller.view.backgroundColor = .clear
        view.addSubview(controller.view)
        controller.didMove(toParent: self)
        hosting = controller
    }
}
