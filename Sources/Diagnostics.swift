import Foundation
import UserNotifications

enum DiagLog {
    private static let lock = NSLock()
    private static let key = "chdv.diagLines"
    private static let maxLines = 120

    static func add(_ line: String) {
        var clean = line
        for badKey in ["Cookie", "Authorization", "chdv_gate="] {
            if let r = clean.range(of: badKey, options: .caseInsensitive) {
                clean = String(clean[..<r.lowerBound]) + "<скрыто>"
            }
        }
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        let stamped = "\(f.string(from: Date())) \(clean)"
        lock.lock()
        defer { lock.unlock() }
        var arr = UserDefaults.standard.stringArray(forKey: key) ?? []
        arr.append(stamped)
        if arr.count > maxLines { arr = Array(arr.suffix(maxLines)) }
        UserDefaults.standard.set(arr, forKey: key)
    }

    static func all() -> [String] {
        lock.lock(); defer { lock.unlock() }
        return UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func text() -> String {
        let lines = all()
        let header = "CHDV CLI iOS диагностика • версия \(appVersion) • время \(ISO8601DateFormatter().string(from: Date()))\n"
        return lines.isEmpty ? header + "(журнал пуст)" : header + lines.joined(separator: "\n")
    }

    static var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    static func clear() {
        lock.lock(); defer { lock.unlock() }
        UserDefaults.standard.set([], forKey: key)
    }
}

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    private override init() { super.init() }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
}

enum LocalNotifier {
    static var enabled = true

    static func requestAuthIfNeeded() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func send(title: String, body: String) {
        guard enabled else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = String(body.prefix(180))
            content.sound = ((UserDefaults.standard.object(forKey: "chdv.notifySound") as? Bool) ?? true) ? .default : nil
            let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
            center.add(req, withCompletionHandler: nil)
        }
    }
}
