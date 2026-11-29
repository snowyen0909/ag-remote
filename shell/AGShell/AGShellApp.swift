import SwiftUI

@main
struct AGShellApp: App {
    @StateObject private var model = ShellModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(Palette.accent)
        }
    }
}

/// 色彩沿用 design-system/MASTER.md
enum Palette {
    static let background = Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255)
    static let bar = Color(red: 30 / 255, green: 41 / 255, blue: 59 / 255)
    static let border = Color(red: 71 / 255, green: 85 / 255, blue: 105 / 255)
    static let foreground = Color(red: 248 / 255, green: 250 / 255, blue: 252 / 255)
    static let muted = Color(red: 148 / 255, green: 163 / 255, blue: 184 / 255)
    static let accent = Color(red: 34 / 255, green: 197 / 255, blue: 94 / 255)
    static let warning = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
    static let destructive = Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255)
    static let minTap: CGFloat = 44
}
