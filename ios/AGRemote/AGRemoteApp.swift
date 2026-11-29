import GoogleSignIn
import SwiftUI
import UserNotifications

@main
struct AGRemoteApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = AppStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .onOpenURL { GIDSignIn.sharedInstance.handle($0) }
                .task { await store.start() }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await store.start() }
            case .background:
                store.disconnect()  // iOS 背景會斷 WebSocket，改靠推播
            default:
                break
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let approvalCategory = "APPROVAL"
    static let allowAction = "ALLOW"
    static let denyAction = "DENY"

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let allow = UNNotificationAction(identifier: Self.allowAction, title: "允許",
                                         options: [.authenticationRequired])
        let deny = UNNotificationAction(identifier: Self.denyAction, title: "拒絕",
                                        options: [.destructive])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.approvalCategory, actions: [allow, deny],
                                   intentIdentifiers: [], options: [])
        ])
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            DispatchQueue.main.async { application.registerForRemoteNotifications() }
        }
        GIDSignIn.sharedInstance.restorePreviousSignIn { _, _ in }
        return true
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in await AppStore.shared.registerDevice(hex) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // 沒有 Apple Developer 推播設定時會走到這裡，App 其他功能不受影響
    }

    // App 在前景時也顯示通知
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    // 點通知上的「允許／拒絕」
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let approvalId = info["approvalId"] as? String else { return }
        switch response.actionIdentifier {
        case Self.allowAction:
            await Self.resolve(approvalId, allow: true)
        case Self.denyAction:
            await Self.resolve(approvalId, allow: false)
        default:
            break
        }
    }

    @MainActor
    private static func resolve(_ id: String, allow: Bool) async {
        await AppStore.shared.resolve(id, allow: allow)
    }
}
