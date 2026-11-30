import SwiftUI

/// 全局配色与常用样式
enum Theme {
    static let background = Color(red: 0.055, green: 0.067, blue: 0.086)   // #0E1116
    static let card = Color(red: 0.09, green: 0.106, blue: 0.133)          // #171B22
    static let cardSoft = Color(red: 0.12, green: 0.14, blue: 0.17)
    static let stroke = Color.white.opacity(0.07)
    static let accent = Color(red: 0.31, green: 0.56, blue: 1.0)           // #4F8FFF
    static let accentSoft = Color(red: 0.23, green: 0.43, blue: 0.85)
    static let text = Color.white.opacity(0.94)
    static let textDim = Color.white.opacity(0.52)
    static let danger = Color(red: 1.0, green: 0.42, blue: 0.42)
}

struct StatusDot: View {
    let state: ChatClient.ConnectionState

    var color: Color {
        switch state {
        case .ready: return Color(red: 0.35, green: 0.86, blue: 0.55)
        case .connecting: return Color(red: 0.98, green: 0.76, blue: 0.35)
        case .failed: return Theme.danger
        case .idle: return Color.white.opacity(0.25)
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .overlay(Circle().stroke(color.opacity(0.35), lineWidth: 3).blur(radius: 1.5))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var filled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(filled ? Color.white : Theme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(filled
                          ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, Theme.accentSoft],
                                                         startPoint: .topLeading,
                                                         endPoint: .bottomTrailing))
                          : AnyShapeStyle(Theme.cardSoft))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: filled ? 0 : 1)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
    }
}
