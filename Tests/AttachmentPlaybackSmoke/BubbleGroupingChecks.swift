import UIKit

enum BubbleGroupingChecks {
    static func run() throws {
        func check(_ condition: Bool, _ message: String) throws {
            if !condition { throw NSError(domain: "BubbleGroupingChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 12))!
        try check(MessageBubbleGrouping.sameTimeWindow(noon, noon.addingTimeInterval(299), calendar: calendar), "Nearby messages can share a bubble")
        try check(!MessageBubbleGrouping.sameTimeWindow(noon, noon.addingTimeInterval(300), calendar: calendar), "Five minutes starts another bubble")
        let midnight = calendar.startOfDay(for: noon)
        try check(!MessageBubbleGrouping.sameTimeWindow(midnight.addingTimeInterval(-1), midnight.addingTimeInterval(1), calendar: calendar), "A day boundary always splits bubbles")
        let isolated = MessageBubbleGrouping.exposedCorners(older: false, newer: false)
        let oldest = MessageBubbleGrouping.exposedCorners(older: false, newer: true)
        let middle = MessageBubbleGrouping.exposedCorners(older: true, newer: true)
        let newest = MessageBubbleGrouping.exposedCorners(older: true, newer: false)
        try check(oldest.contains(.layerMinXMinYCorner) && !oldest.contains(.layerMinXMaxYCorner), "Only the top of an older message is rounded")
        try check(newest.contains(.layerMinXMaxYCorner) && !newest.contains(.layerMinXMinYCorner), "Only the bottom of the newest message is rounded")
        try check(middle.isEmpty && oldest.union(newest) == isolated, "Middle surfaces join without interior rounded gaps")
        print("Bubble grouping: five-minute/day boundaries and continuous UIKit corner masks PASS")
    }
}
