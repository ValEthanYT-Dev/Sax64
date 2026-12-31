import SwiftUI
import UIKit

/// Grille 8x8 multitouch (UIKit pour des appuis et relâchements fiables).
struct PadGridView: UIViewRepresentable {
    var pads: [PadConfig]
    var activeMask: UInt64
    var selectedPad: Int
    var onDown: (Int) -> Void
    var onUp: (Int) -> Void

    func makeUIView(context: Context) -> MultiTouchGrid { MultiTouchGrid() }

    func updateUIView(_ grid: MultiTouchGrid, context: Context) {
        grid.onDown = onDown
        grid.onUp = onUp
        grid.update(pads: pads, activeMask: activeMask, selected: selectedPad)
    }
}

final class MultiTouchGrid: UIView {
    var onDown: (Int) -> Void = { _ in }
    var onUp: (Int) -> Void = { _ in }
    private var cells: [UILabel] = []
    private var touched: [ObjectIdentifier: Int] = [:]

    private let accent = UIColor(red: 232 / 255, green: 200 / 255, blue: 74 / 255, alpha: 1)
    private let filled = UIColor(red: 51 / 255, green: 65 / 255, blue: 85 / 255, alpha: 1)
    private let empty = UIColor(red: 30 / 255, green: 41 / 255, blue: 59 / 255, alpha: 1)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        for _ in 0..<64 {
            let label = UILabel()
            label.textAlignment = .center
            label.numberOfLines = 3
            label.font = .systemFont(ofSize: 10, weight: .semibold)
            label.layer.cornerRadius = 6
            label.layer.masksToBounds = true
            addSubview(label)
            cells.append(label)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    private var side: CGFloat { min(bounds.width, bounds.height) }
    private var origin: CGPoint { CGPoint(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = side / 8
        for (index, cell) in cells.enumerated() {
            let row = 7 - index / 8 // pad 0 en bas, comme le Launchpad
            cell.frame = CGRect(x: origin.x + CGFloat(index % 8) * size,
                                y: origin.y + CGFloat(row) * size,
                                width: size, height: size).insetBy(dx: 2, dy: 2)
        }
    }

    func update(pads: [PadConfig], activeMask: UInt64, selected: Int) {
        for (index, cell) in cells.enumerated() {
            let pad = pads[index]
            let active = activeMask & (UInt64(1) << UInt64(index)) != 0
            cell.backgroundColor = active ? accent : (pad.file == nil ? empty : filled)
            cell.textColor = active ? .black : .white
            cell.text = pad.file == nil ? "\(pad.note)" : "\(pad.name)\n\(pad.note)"
            cell.layer.borderWidth = index == selected ? 3 : 0
            cell.layer.borderColor = UIColor.white.cgColor
        }
    }

    private func pad(at point: CGPoint) -> Int? {
        let x = point.x - origin.x, y = point.y - origin.y
        guard side > 0, x >= 0, y >= 0, x < side, y < side else { return nil }
        let column = Int(x / (side / 8)), row = 7 - Int(y / (side / 8))
        return row * 8 + column
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let index = pad(at: touch.location(in: self)) else { continue }
            touched[ObjectIdentifier(touch)] = index
            onDown(index)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }

    private func finish(_ touches: Set<UITouch>) {
        for touch in touches {
            if let index = touched.removeValue(forKey: ObjectIdentifier(touch)) { onUp(index) }
        }
    }
}
