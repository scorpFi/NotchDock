// Run from the project root with Swift 6. No calendar access or saved reminders needed.
// swiftc -swift-version 6 -O Sources/NotchDock/{RemindersStore,ScheduleEditor,UpcomingModulesView,DrawerStyle}.swift Tests/ReminderBackgroundCheck.swift -o build/check-reminders && build/check-reminders
import Foundation
import EventKit
@main struct ReminderBackgroundCheck {
    static func main() async {
        await Task.detached {
            dispatchPrecondition(condition: .notOnQueue(.main))
            let store = EKEventStore()
            let list = EKCalendar(for: .reminder, eventStore: store)
            list.title = "Test"
            let reminders = ["B", "A"].map { name in
                let reminder = EKReminder(eventStore: store)
                reminder.title = name
                reminder.calendar = list
                reminder.dueDateComponents = Calendar(identifier: .gregorian).dateComponents([.calendar, .year, .month, .day], from: Date())
                return reminder
            }
            reminders[0].addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: nil))
            let recurring = RemindersStore.editDraft(for: reminders[0])
            precondition(recurring.repeatingReminder && recurring.scheduled)
            precondition(!RemindersStore.editDraft(for: reminders[1]).repeatingReminder)
            for _ in 0..<50 {
                let items = RemindersStore.reminderItems(from: reminders)
                precondition(items.map(\.repeats) == [false, true])
                precondition(items.allSatisfy { $0.editable == list.allowsContentModifications })
                precondition(items.map(\.title) == ["A","B"] && items.allSatisfy(\.isDueToday))
            }
            let invalid = EKReminder(eventStore: store)
            let duplicate = reminders[1]
            let unique = RemindersStore.reminderItems(from: reminders + [duplicate, invalid])
            precondition(unique.count == 2)
            let due = unique[0].dueDate!
            precondition(!unique[0].isOverdue(at: due.addingTimeInterval(1800)))
            precondition(unique[0].isOverdue(at: Calendar.current.dateInterval(of: .day, for: due)!.end))
            let zone = TimeZone(identifier: "Asia/Tokyo")!
            let timed = ScheduleDraft(date: Date(timeIntervalSince1970: 1_800_000_000),
                                      timed: true, scheduled: true, dueTimeZone: zone)
            precondition(timed.due?.calendar?.identifier == .gregorian && timed.due?.timeZone == zone)
            precondition(timed.due.flatMap(ScheduleDraft.reminderDate) == timed.date)
            duplicate.dueDateComponents = timed.due
            let item = RemindersStore.reminderItems(from: [duplicate])[0]
            precondition(!item.isOverdue(at: timed.date.addingTimeInterval(-1)))
            precondition(item.isOverdue(at: timed.date.addingTimeInterval(1)))
            duplicate.isCompleted = true
            precondition(RemindersStore.reminderItems(from: reminders).count == 1)
            print("50 background conversions, stale records, duplicates, overdue state and time zones passed")
        }.value
    }
}
