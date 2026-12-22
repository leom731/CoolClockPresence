#if os(macOS)
import Combine
import EventKit
import Foundation

/// Keeps a private record of the reminders scheduled by this Mac. Never sweeps an
/// entire list, which might also contain reminders added by the user or another Mac.
@MainActor
final class StudyTimerReminders: ObservableObject {
    private enum Key {
        static let enabled = "studyTimer.iCloudReminders"
        static let list = "studyTimer.reminderListID"
        static let items = "studyTimer.reminderDatesByID"
    }

    @Published private(set) var isEnabled: Bool
    @Published private(set) var isRequestingAccess = false
    @Published private(set) var issue: String?
    @Published private(set) var scheduledDates: [Date] = []
    @Published private(set) var testDate: Date?

    private let defaults = UserDefaults.standard
    private lazy var store = EKEventStore()
    private var schedule: StudyTimerSchedule?
    private var cleanup: Task<Void, Never>?
    private let completionDelay: TimeInterval = 5 * 60
    private let notes = "CoolClockPresence · Work/Study Timer"

    init() {
        isEnabled = defaults.bool(forKey: Key.enabled)
        // Sessions do not survive a relaunch. Cancel any outstanding alerts after a crash.
        if isEnabled { synchronize() }
    }

    func setEnabled(_ enabled: Bool) {
        guard !isRequestingAccess else { return }
        if enabled && EKEventStore.authorizationStatus(for: .reminder) == .notDetermined {
            isRequestingAccess = true
            Task {
                defer { isRequestingAccess = false }
                do {
                    _ = try await store.requestFullAccessToReminders()
                    applyPreference(true)
                } catch {
                    issue = error.localizedDescription
                }
            }
        } else {
            applyPreference(enabled)
        }
    }

    private func applyPreference(_ enabled: Bool) {
        if enabled {
            guard hasAccess(), iCloudSource() != nil else { return }
        }
        isEnabled = enabled
        defaults.set(enabled, forKey: Key.enabled)
        synchronize()
    }

    func update(_ schedule: StudyTimerSchedule?) {
        self.schedule = schedule
        testDate = nil
        if isEnabled { synchronize() }
    }

    func toggleTest() {
        guard isEnabled, schedule == nil else { return }
        let now = Date()
        // Leave time for the iPhone to receive the reminder before it is due.
        testDate = (testDate ?? .distantPast) > now ? nil : now.addingTimeInterval(120)
        synchronize()
    }

    private func hasAccess() -> Bool {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
            issue = "Allow CoolClockPresence in System Settings → Privacy & Security → Reminders, then try again."
            return false
        }
        return true
    }

    private func iCloudSource() -> EKSource? {
        // Other CalDAV accounts (and the default list) need not belong to iCloud.
        let source = store.calendars(for: .reminder).first { list in
            guard let source = list.source, !source.isDelegate, list.allowsContentModifications else { return false }
            return (source.sourceType == .calDAV || source.sourceType == .mobileMe)
                && source.title.caseInsensitiveCompare("iCloud") == .orderedSame
        }?.source
        if source == nil {
            issue = "Turn on iCloud for Reminders on this Mac. Check that the account is named iCloud and has a list you can edit."
        }
        return source
    }

    private func timerList(in source: EKSource) throws -> EKCalendar {
        if let id = defaults.string(forKey: Key.list),
           let list = store.calendar(withIdentifier: id),
           list.source?.sourceIdentifier == source.sourceIdentifier, list.allowsContentModifications {
            return list
        }
        let list = EKCalendar(for: .reminder, eventStore: store)
        list.source = source
        list.title = "CoolClockPresence"
        try store.saveCalendar(list, commit: true)
        defaults.set(list.calendarIdentifier, forKey: Key.list)
        return list
    }

    private func synchronize() {
        cleanup?.cancel()
        issue = nil
        scheduledDates = []
        if !isEnabled { testDate = nil }
        var items = defaults.dictionary(forKey: Key.items) as? [String: Date] ?? [:]
        guard isEnabled || !items.isEmpty else { return }
        guard hasAccess() else { return }

        let now = Date()
        var upcoming: [(date: Date, title: String)] = []
        if isEnabled {
            if let testDate, testDate > now {
                upcoming = [(testDate, "CoolClockPresence test reminder")]
            } else if let schedule {
                upcoming = schedule.blocks.filter { $0.end > now }.map { ($0.end, $0.reminderTitle) }
            }
        }
        defer {
            // Record successful writes even if a later save failed.
            defaults.set(items, forKey: Key.items)
            scheduledDates = items.values.filter { $0 > now }.sorted()
        }

        do {
            for (id, date) in items {
                if upcoming.contains(where: { $0.date == date }) { continue }
                // Completing a just-fired reminder could clear its alert on the phone.
                if date <= now && now.timeIntervalSince(date) < completionDelay {
                    if !isEnabled { items[id] = nil }
                    continue
                }
                try retireReminder(id: id, completed: date <= now)
                items[id] = nil
            }

            let missing = upcoming.filter { !items.values.contains($0.date) }
            if !missing.isEmpty {
                guard let source = iCloudSource() else { return }
                let list = try timerList(in: source)
                let additions = try missing.map { date, title in
                    try makeReminder(in: list, title: title, date: date)
                }
                try store.commit()
                for (reminder, alert) in zip(additions, missing) {
                    items[reminder.calendarItemIdentifier] = alert.date
                }
            }
        } catch {
            store.reset()
            issue = "Couldn’t update timer reminders. Check the CoolClockPresence list in Reminders. \(error.localizedDescription)"
            return
        }

        if let first = items.values.min() {
            let delay = first.timeIntervalSinceNow + completionDelay
            cleanup = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(1, delay)))
                guard !Task.isCancelled else { return }
                self?.synchronize()
            }
        }
    }

    private func retireReminder(id: String, completed: Bool) throws {
        guard let listID = defaults.string(forKey: Key.list),
              let reminder = store.calendarItem(withIdentifier: id) as? EKReminder,
              reminder.calendar?.calendarIdentifier == listID,
              reminder.notes == notes, !reminder.isCompleted else { return }
        if completed {
            reminder.isCompleted = true
            try store.save(reminder, commit: true)
        } else {
            try store.remove(reminder, commit: true)
        }
    }

    private func makeReminder(in list: EKCalendar, title: String, date: Date) throws -> EKReminder {
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        reminder.title = title
        reminder.notes = notes
        let components = Calendar(identifier: .gregorian).dateComponents(
            [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: date
        )
        reminder.startDateComponents = components
        reminder.dueDateComponents = components
        reminder.addAlarm(EKAlarm(absoluteDate: date))
        try store.save(reminder, commit: false)
        return reminder
    }
}
#endif
