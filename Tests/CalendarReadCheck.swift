// Uses only synthetic, unsaved EventKit objects. No account access required.
import Foundation
import EventKit

@main struct CalendarReadCheck {
    static func main() async {
        await Task.detached {
            dispatchPrecondition(condition: .notOnQueue(.main))
            let store = EKEventStore()
            let list = EKCalendar(for: .event, eventStore: store)
            list.title = "Fixture"
            let event = EKEvent(eventStore: store)
            precondition(CalendarReader.makeItem(from: event) == nil)
            event.calendar = list
            precondition(CalendarReader.makeItem(from: event) == nil)

            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "Europe/London")!
            let day = cal.date(from: .init(year: 2026, month: 3, day: 29))!
            let nextDay = cal.date(byAdding: .day, value: 1, to: day)!
            precondition(nextDay.timeIntervalSince(day) == 23 * 3600)
            let late = nextDay.addingTimeInterval(-900)
            precondition(CalendarStore.suggestedStart(on: day, now: late, calendar: cal) == nextDay)
            precondition(cal.component(.hour, from: CalendarStore.suggestedStart(on: nextDay, now: late, calendar: cal)) == 9)

            event.startDate = day
            event.endDate = nextDay
            event.title = "  "
            event.notes = "https://zoom.us.example.org/ and https://notwebex.com/"
            let item = CalendarReader.makeItem(from: event)!
            precondition(item.title == "Untitled Event" && item.meetingURL == nil)
            event.notes = "https://uk.zoom.us/j/123456"
            let second = CalendarReader.makeItem(from: event)!
            precondition(second.meetingURL?.host == "uk.zoom.us" && item.id == second.id)
            event.addRecurrenceRule(.init(recurrenceWith: .daily, interval: 1, end: nil))
            precondition(CalendarReader.makeItem(from: event)?.editID == nil)

            let (index, dots) = CalendarReader.monthData(Array(repeating: event, count: 10_000) + [EKEvent(eventStore: store)],
                                                        from: day, to: nextDay.addingTimeInterval(86400), calendar: cal)
            precondition(index.count == 10_000 && dots.count == 1 && dots[day]?.count == 3)
            let tomorrow = Calendar.current.dateInterval(of: .day, for: Date())!.end
            var draft = ScheduleDraft(date: tomorrow.addingTimeInterval(-3600), end: tomorrow, timed: true)
            draft.setAllDay(true)
            precondition(draft.eventInterval?.end == tomorrow)
            draft.setAllDay(false)
            precondition(draft.eventInterval?.duration == 3600)
            draft.moveStart(to: tomorrow)
            precondition(draft.eventInterval?.duration == 3600)
            print("Calendar background conversion, 10,000 monthly entries, link detection and date boundaries passed")
        }.value
    }
}
