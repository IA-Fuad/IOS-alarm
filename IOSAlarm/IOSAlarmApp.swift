import SwiftUI
import UserNotifications

@main
struct IOSAlarmApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            AlarmListView()
                .environment(appDelegate.store)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { appDelegate.store.refresh() }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    lazy var store = AlarmStore()
    private let notificationDelegate = NotificationDelegate()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        notificationDelegate.store = store
        UNUserNotificationCenter.current().delegate = notificationDelegate
        NotificationScheduler.shared.registerCategories()
        Task {
            await NotificationScheduler.shared.requestAuthorization()
            self.store.refresh()
        }
        return true
    }
}

/// Routes notification callbacks to the store on the main actor.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    weak var store: AlarmStore?

    /// An alarm went off while the app is open: show the full-screen ringing view.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let alarmID = notification.request.content.userInfo[NotificationScheduler.alarmIDKey] as? String
        Task { @MainActor in
            self.store?.alarmDidFire(alarmID: alarmID)
        }
        completionHandler([.list])
    }

    /// The user tapped the notification or one of its actions (Snooze / Stop).
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let alarmID = response.notification.request.content.userInfo[NotificationScheduler.alarmIDKey] as? String
        let action = response.actionIdentifier
        Task { @MainActor in
            await self.store?.handleNotificationAction(action, alarmID: alarmID)
            completionHandler()
        }
    }
}
