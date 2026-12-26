import Foundation
#if os(iOS)
import UserNotifications
#endif

/// Uhrzeiten ("HH:mm", Ortszeit) der Schnellauswahl, auf allen Geräten gleich (`/settings`).
public struct ReminderTimes: Equatable, Sendable {
    public var evening: String
    public var morning: String
    public var weekend: String
    public var nextWeek: String

    public init(evening: String = "18:00", morning: String = "09:00",
                weekend: String = "10:00", nextWeek: String = "09:00") {
        self.evening = evening
        self.morning = morning
        self.weekend = weekend
        self.nextWeek = nextWeek
    }

    /// Aus den Server-Settings; fehlende Werte bleiben beim Standard.
    public init(settings: [String: String]) {
        self.init()
        if let v = settings["reminderEveningTime"], !v.isEmpty { evening = v }
        if let v = settings["reminderMorningTime"], !v.isEmpty { morning = v }
        if let v = settings["reminderWeekendTime"], !v.isEmpty { weekend = v }
        if let v = settings["reminderNextWeekTime"], !v.isEmpty { nextWeek = v }
    }

    public var serverDict: [String: String] {
        [
            "reminderEveningTime": evening,
            "reminderMorningTime": morning,
            "reminderWeekendTime": weekend,
            "reminderNextWeekTime": nextWeek,
        ]
    }
}

public enum QuickReminder: String, CaseIterable, Sendable {
    case tonight, tomorrow, weekend, nextWeek

    public var localizationKey: String { "reminders.quick.\(rawValue)" }

    /// Dieselben Regeln wie in Weboberfläche, Android und den Browser-Erweiterungen:
    /// "Heute Abend" entfällt, wenn die Zeit vorbei ist, "Wochenende" ist der nächste
    /// Samstag mit der Zeit in der Zukunft, "Nächste Woche" der nächste Montag nach heute.
    public static func choices(
        _ times: ReminderTimes, now: Date = Date(), calendar: Calendar = .current
    ) -> [(kind: QuickReminder, date: Date)] {
        func at(_ dayOffset: Int, _ time: String) -> Date? {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2,
                  let day = calendar.date(byAdding: .day, value: dayOffset, to: now)
            else { return nil }
            return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
        }
        // 1 = Sonntag … 7 = Samstag
        let weekday = calendar.component(.weekday, from: now)
        let toSaturday = (7 - weekday + 7) % 7
        var weekend = at(toSaturday, times.weekend)
        if let date = weekend, date <= now { weekend = at(toSaturday + 7, times.weekend) }
        let toMonday = (2 - weekday + 7) % 7

        let all: [(QuickReminder, Date?)] = [
            (.tonight, at(0, times.evening)),
            (.tomorrow, at(1, times.morning)),
            (.weekend, weekend),
            (.nextWeek, at(toMonday == 0 ? 7 : toMonday, times.nextWeek)),
        ]
        return all.compactMap { kind, date in
            guard let date, date > now else { return nil }
            return (kind: kind, date: date)
        }
    }
}

/// Die lokale Mitteilung zu einer Erinnerung. App und Share Extension benutzen dieselbe
/// Kennung je Artikel, so entsteht keine zweite Mitteilung.
public enum ReminderNotification {

    /// So kurz vor der Erinnerung gleichen andere Geräte vielleicht nicht mehr rechtzeitig ab.
    public static let syncHintInterval: TimeInterval = 30 * 60

    public static let identifierPrefix = "merlin-reminder-"

    /// Eine Stunde nach dem Termin wird die Erinnerung nirgends mehr angezeigt.
    public static let lifetime: TimeInterval = 60 * 60

    public static func isExpired(_ date: Date, now: Date = Date()) -> Bool {
        date <= now.addingTimeInterval(-lifetime)
    }

    public static let categoryIdentifier = "merlin.reminder"
    public static let openActionIdentifier = "merlin.reminder.open"
    public static let dismissActionIdentifier = "merlin.reminder.dismiss"

    public static func identifier(articleId: Int) -> String { "\(identifierPrefix)\(articleId)" }

    #if os(iOS)
    /// Die Knöpfe an der Mitteilung; die App meldet die Kategorie beim Start an.
    public static func category(openTitle: String, dismissTitle: String) -> UNNotificationCategory {
        UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [
                UNNotificationAction(identifier: openActionIdentifier, title: openTitle, options: [.foreground]),
                UNNotificationAction(identifier: dismissActionIdentifier, title: dismissTitle, options: []),
            ],
            intentIdentifiers: []
        )
    }

    public static func request(articleId: Int, title: String, body: String, date: Date) -> UNNotificationRequest {
        let content      = UNMutableNotificationContent()
        // `body` endet mit einem Doppelpunkt, der Name des Gespeicherten folgt darauf.
        content.title    = "Merlin"
        content.body     = "\(body) \(title)"
        content.sound    = .default
        content.userInfo = ["articleId": articleId, "remindAt": Int(date.timeIntervalSince1970)]
        content.categoryIdentifier = categoryIdentifier

        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute], from: date)
        return UNNotificationRequest(
            identifier: identifier(articleId: articleId),
            content:    content,
            trigger:    UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        )
    }
    #endif
}
