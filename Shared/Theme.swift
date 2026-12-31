import SwiftUI

enum Theme {
    static let background = Color(red: 0, green: 0, blue: 127 / 255)          // #00007F
    static let panel = Color(red: 30 / 255, green: 41 / 255, blue: 59 / 255)  // dark slate
    static let accent = Color(red: 232 / 255, green: 200 / 255, blue: 74 / 255) // #e8c84a
}

struct AccentButtonStyle: ButtonStyle {
    var color: Color = Theme.accent
    var foreground: Color = .black
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(color.opacity(configuration.isPressed ? 0.6 : 1))
            .foregroundColor(foreground)
            .cornerRadius(8)
    }
}
