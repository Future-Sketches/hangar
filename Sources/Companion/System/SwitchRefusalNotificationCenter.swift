import CompanionCore
import Foundation
@preconcurrency import UserNotifications

/// Delivers deduplicated macOS Notification Center alerts when an automatic display-change setup
/// switch is refused. Guards `.app` bundle execution so unbundled binaries never crash.
@MainActor
enum SwitchRefusalNotificationCenter {
    private static var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    static func post(_ alert: SwitchRefusalNotification) {
        guard isBundledApp else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            let allowed: Bool
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                allowed = true
            case .notDetermined:
                allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            case .denied:
                allowed = false
            @unknown default:
                allowed = false
            }
            guard allowed else { return }

            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            let request = UNNotificationRequest(identifier: alert.id, content: content, trigger: nil)
            do {
                try await center.add(request)
                DiagLog.shared.log("notify", "posted refused-switch notification: \(alert.title)")
            } catch {
                DiagLog.shared.log("notify", "switch refusal notification failed: \(error.localizedDescription)")
            }
        }
    }

    static func clear(identifier: String = SwitchRefusalNotification.identifier) {
        guard isBundledApp else { return }
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
