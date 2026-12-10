import Foundation
import UserNotifications

/// Posts threat alerts with actions and routes the user's choice back to the app.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    var onAction: ((String, UUID) -> Void)?
    private var registered = false

    func register() {
        guard !registered else { return }
        registered = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let delete = UNNotificationAction(
            identifier: "DELETE",
            title: "Delete Permanently",
            options: [.destructive]
        )
        let restore = UNNotificationAction(identifier: "RESTORE", title: "Restore")
        let virusTotal = UNNotificationAction(identifier: "VIRUSTOTAL", title: "Check on VirusTotal")
        let category = UNNotificationCategory(
            identifier: "THREAT",
            actions: [delete, restore, virusTotal],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    func requestAuthorization(completion: ((Bool) -> Void)? = nil) {
        register()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { completion?(granted) }
        }
    }

    func notifyThreat(_ item: QuarantineItem, processMessage: String?) {
        let content = UNMutableNotificationContent()
        content.title = "Threat blocked: \(item.fileName)"
        let detection = "\(item.detections.joined(separator: ", ")) moved to quarantine."
        content.body = [detection, processMessage].compactMap { $0 }.joined(separator: " ")
        content.sound = .default
        content.categoryIdentifier = "THREAT"
        content.userInfo = ["id": item.id.uuidString]

        let request = UNNotificationRequest(
            identifier: item.id.uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func notifyScanError(_ message: String) {
        let content = UNMutableNotificationContent()
        content.title = "Scan could not finish"
        content.body = message
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let raw = response.notification.request.content.userInfo["id"] as? String,
           let id = UUID(uuidString: raw) {
            let action = response.actionIdentifier
            DispatchQueue.main.async {
                self.onAction?(action, id)
            }
        }
        completionHandler()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
