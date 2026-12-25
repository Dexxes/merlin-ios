import SwiftUI
#if canImport(MerlinShared)
import MerlinShared
#endif

/// Die Uhrzeiten der Schnellauswahl für Erinnerungen, für alle Geräte.
struct ReminderTimesSection: View {
    let onChange: () -> Void

    @State private var times = PreferencesStore.shared.reminderTimes

    var body: some View {
        Section {
            row(QuickReminder.tonight, \.evening)
            row(QuickReminder.tomorrow, \.morning)
            row(QuickReminder.weekend, \.weekend)
            row(QuickReminder.nextWeek, \.nextWeek)
        } header: {
            Text(L("reminders.settings.title"))
        } footer: {
            Text(L("reminders.settings.footer"))
        }
        .task {
            await ReminderService.shared.sync()
            times = PreferencesStore.shared.reminderTimes
        }
    }

    private func row(_ kind: QuickReminder, _ path: WritableKeyPath<ReminderTimes, String>) -> some View {
        DatePicker(
            L(String.LocalizationValue(kind.localizationKey)),
            selection: Binding(
                get: { Self.date(times[keyPath: path]) },
                set: { new in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: new)
                    times[keyPath: path] = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
                    PreferencesStore.shared.reminderTimes = times
                    onChange()
                }
            ),
            displayedComponents: .hourAndMinute
        )
    }

    private static func date(_ time: String) -> Date {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(
            bySettingHour: parts.first ?? 9, minute: parts.count > 1 ? parts[1] : 0, second: 0, of: Date()
        ) ?? Date()
    }
}
