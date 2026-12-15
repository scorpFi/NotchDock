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
            print("50 background fetch conversions passed")
        }.value
    }
}
