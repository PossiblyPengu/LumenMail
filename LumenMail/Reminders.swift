//
//  Reminders.swift
//  LumenMail
//
//  Snooze times and quiet local reminders. Nothing here adds badges or
//  pressure; notifications are optional and always gentle.
//

import Foundation
import UserNotifications

enum ReminderKeys {
    static let notificationsEnabled = "reminders.notifications"
}

enum SnoozeSchedule {
    static func laterToday(from now: Date = Date(), calendar: Calendar = .current) -> Date {
        let six = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now)
        if let six, six > now.addingTimeInterval(15 * 60) {
            return six
        }
        let nine = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: now)
        if let nine, nine > now.addingTimeInterval(15 * 60) {
            return nine
        }
        return now.addingTimeInterval(3 * 3600)
    }

    static func tomorrow(from now: Date = Date(), calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: now)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: start) ?? now.addingTimeInterval(24 * 3600)
        return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: nextDay) ?? nextDay
    }

    static func nextWeek(from now: Date = Date(), calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: now)
        // Calendar weekday: Sunday = 1, Monday = 2.
        let daysUntilMonday = (2 - weekday + 7) % 7
        let offset = daysUntilMonday == 0 ? 7 : daysUntilMonday
        let monday = calendar.date(byAdding: .day, value: offset, to: start) ?? now.addingTimeInterval(7 * 86400)
        return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: monday) ?? monday
    }

    static func followUp(from now: Date = Date(), calendar: Calendar = .current) -> Date {
        let twoDays = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(2 * 86400)
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: twoDays) ?? twoDays.addingTimeInterval(9 * 3600)
    }
}

enum ReminderCenter {
    static func configure() {
        UNUserNotificationCenter.current().delegate = ReminderNotificationDelegate.shared
    }

    static var notificationsEnabled: Bool {
        UserDefaults.standard.object(forKey: ReminderKeys.notificationsEnabled) as? Bool ?? true
    }

    private static func snoozeID(_ threadID: String) -> String { "lumen-snooze-\(threadID)" }
    private static func followUpID(_ threadID: String) -> String { "lumen-followup-\(threadID)" }

    private static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        @unknown default:
            return false
        }
    }

    static func scheduleSnooze(threadID: String, until date: Date, sender: String, subject: String) {
        guard notificationsEnabled, date > Date() else { return }
        let title = "Back in your inbox"
        let cleanSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = cleanSubject.isEmpty
            ? "An email is back when you're ready."
            : "\(sender) — \(cleanSubject) is back when you're ready."
        let identifier = snoozeID(threadID)
        Task {
            guard await requestAuthorization(), notificationsEnabled else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    static func scheduleFollowUp(threadID: String, at date: Date, recipient: String, subject: String) {
        guard notificationsEnabled, date > Date() else { return }
        let cleanRecipient = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: String
        if cleanSubject.isEmpty {
            body = "Still waiting on \(cleanRecipient.isEmpty ? "your email" : cleanRecipient)? No rush — follow up only if you want to."
        } else {
            body = "Still waiting on a reply about \"\(cleanSubject)\"? No rush — follow up only if you want to."
        }
        let identifier = followUpID(threadID)
        Task {
            guard await requestAuthorization(), notificationsEnabled else { return }
            let content = UNMutableNotificationContent()
            content.title = "A gentle nudge"
            content.body = body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    static func cancelSnooze(threadID: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [snoozeID(threadID)])
    }

    static func cancelFollowUp(threadID: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [followUpID(threadID)])
    }

    static func cancelAll(for threadID: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [snoozeID(threadID), followUpID(threadID)])
    }

    static func cancelAllPending() {
        let center = UNUserNotificationCenter.current()
        Task {
            let pending = await center.pendingNotificationRequests()
            let ids = pending.map { $0.identifier }.filter { $0.hasPrefix("lumen-snooze-") || $0.hasPrefix("lumen-followup-") }
            if !ids.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: ids)
            }
        }
    }
}

final class ReminderNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }
}
