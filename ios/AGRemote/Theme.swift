import SwiftUI

/// 設計系統（由 ui-ux-pro-max 產生：Dark Mode (OLED)，「程式碼深色 + 執行綠」）
/// 詳見 design-system/MASTER.md。畫面裡不要直接寫色碼，一律用這裡的語意名稱。
enum Theme {
    static let background = Color(hex: 0x0F172A)
    static let card = Color(hex: 0x1B2336)
    static let muted = Color(hex: 0x272F42)
    static let primary = Color(hex: 0x1E293B)
    static let secondary = Color(hex: 0x334155)
    static let border = Color(hex: 0x475569)
    static let foreground = Color(hex: 0xF8FAFC)
    static let mutedForeground = Color(hex: 0x94A3B8)
    static let accent = Color(hex: 0x22C55E)
    static let onAccent = Color(hex: 0x0F172A)
    static let destructive = Color(hex: 0xEF4444)
    static let warning = Color(hex: 0xF59E0B)

    // 間距：4/8 節奏
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s6: CGFloat = 24

    static let radius: CGFloat = 14
    static let minTap: CGFloat = 44

    static func color(for status: SessionStatus) -> Color {
        switch status {
        case .running, .starting: return accent
        case .waitingApproval: return warning
        case .error: return destructive
        default: return mutedForeground
        }
    }

    static func icon(for status: SessionStatus) -> String {
        switch status {
        case .running, .starting: return "bolt.fill"
        case .waitingApproval: return "hand.raised.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .idle: return "checkmark.circle"
        default: return "pause.circle"
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension Font {
    /// 程式碼與指令用等寬字
    static let code = Font.system(.footnote, design: .monospaced)
}

/// 主要按鈕：綠底深字，按下有透明度回饋
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity, minHeight: Theme.minTap)
            .background(Theme.accent.opacity(isEnabled ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Theme.s3)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.border.opacity(0.5), lineWidth: 1))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

/// 工作階段狀態標籤：圖示 + 文字，不只靠顏色
struct StatusBadge: View {
    let status: SessionStatus

    var body: some View {
        Label(status.label, systemImage: Theme.icon(for: status))
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.color(for: status))
            .padding(.horizontal, Theme.s2)
            .padding(.vertical, 3)
            .background(Theme.color(for: status).opacity(0.15), in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityLabel("狀態：\(status.label)")
    }
}
