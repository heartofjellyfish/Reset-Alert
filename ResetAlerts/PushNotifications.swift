import FirebaseCore
import FirebaseMessaging
import SwiftUI
import UserNotifications

@MainActor
final class PushSettings: ObservableObject {
    static let shared = PushSettings()
    private let preferences = UserDefaults.standard
    @Published private(set) var desired = Set<Provider>()
    @Published private(set) var denied = false
    @Published private(set) var status: Status?
    @Published var opened: PushEvent?
    @Published var lastArrival: UUID?
    private var syncing = false
    private var needsSync = false
    private var hasRegistered = false

    enum Status: Equatable {
        case connecting
        case permissionFailed(Provider)
        case subscriptionPending
        case registrationFailed

        var title: String {
            switch self {
            case .connecting: "Connecting…"
            case .permissionFailed: "Permission check failed. Try again."
            case .subscriptionPending: "Subscription pending. Tap to retry."
            case .registrationFailed: "Push unavailable. Tap to retry."
            }
        }
    }

    struct PushEvent: Identifiable {
        let id: String
        let provider: Provider
    }

    private init() {
        desired = Set((preferences.stringArray(forKey: "push.providers") ?? []).compactMap(Provider.init(rawValue:)))
    }

    func set(_ provider: Provider, enabled: Bool) async {
        if enabled {
            do {
                guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
                    denied = true
                    status = nil
                    return
                }
            } catch {
                status = .permissionFailed(provider)
                return
            }
            desired.insert(provider)
        } else {
            desired.remove(provider)
        }
        preferences.set(desired.map(\.rawValue), forKey: "push.providers")
        await activate()
    }

    func retry() async {
        guard let status, status != .connecting else { return }
        self.status = .connecting
        if case let .permissionFailed(provider) = status {
            await set(provider, enabled: true)
        } else {
            await activate()
        }
    }

    func activate() async {
        let permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        denied = permission == .denied
        let previouslyApplied = preferences.stringArray(forKey: "push.applied") ?? []
        if denied { status = nil }
        guard !desired.isEmpty || !previouslyApplied.isEmpty || Messaging.messaging().isAutoInitEnabled else {
            if status == .connecting { status = nil }
            return
        }
        if !denied && !desired.isEmpty { Messaging.messaging().isAutoInitEnabled = true }
        if !hasRegistered {
            if !denied { status = .connecting }
            UIApplication.shared.registerForRemoteNotifications()
        } else {
            await reconcile()
        }
    }

    func registered(_ token: Data) async {
        Messaging.messaging().apnsToken = token
        hasRegistered = true
        await reconcile()
    }

    func registrationFailed() {
        status = .registrationFailed
    }

    func reconcile() async {
        guard hasRegistered else { return }
        if syncing { needsSync = true; return }
        syncing = true
        defer { syncing = false }
        repeat {
            needsSync = false
            do {
                let messaging = Messaging.messaging()
                let token = try await messaging.token()
                let storedToken = preferences.string(forKey: "push.token")
                var applied = Set(preferences.stringArray(forKey: "push.applied") ?? [])
                var target = denied ? Set<String>() : Set(desired.map { $0.rawValue.lowercased() })
                var allTopics = Set(Provider.allCases.map { $0.rawValue.lowercased() })
                #if DEBUG
                allTopics.insert("reset-alerts-qa")
                if !target.isEmpty && ProcessInfo.processInfo.arguments.contains("-ResetAlertsQAPush") {
                    target.insert("reset-alerts-qa")
                }
                #endif
                // FCM can restore subscriptions after token refresh. Reconcile both brands in that case.
                let topics = storedToken == token ? applied.symmetricDifference(target) : allTopics
                for topic in topics.sorted() {
                    if target.contains(topic) {
                        try await messaging.subscribe(toTopic: topic)
                        applied.insert(topic)
                    } else {
                        try await messaging.unsubscribe(fromTopic: topic)
                        applied.remove(topic)
                    }
                    preferences.set(Array(applied), forKey: "push.applied")
                }
                preferences.set(token, forKey: "push.token")
                if target.isEmpty { messaging.isAutoInitEnabled = false }
                status = nil
            } catch {
                status = .subscriptionPending
            }
        } while needsSync
    }
}

final class PushDelegate: NSObject, UIApplicationDelegate, MessagingDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        FirebaseApp.configure()
        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        Task { await PushSettings.shared.registered(token) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Task { @MainActor in PushSettings.shared.registrationFailed() }
    }

    func messaging(_ messaging: Messaging, didReceiveRegistrationToken token: String?) {
        guard token != nil else { return }
        Task { await PushSettings.shared.reconcile() }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await MainActor.run { PushSettings.shared.lastArrival = UUID() }
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let data = response.notification.request.content.userInfo
        guard let id = data["event_id"] as? String, let name = data["provider"] as? String,
              let provider = Provider(rawValue: name), id.hasPrefix(name.lowercased() + "-") else { return }
        await MainActor.run { PushSettings.shared.opened = .init(id: id, provider: provider) }
    }
}
