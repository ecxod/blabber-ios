import UIKit

enum MessageBubbleGrouping {
    static let maximumGap: TimeInterval = 5 * 60

    static func sameTimeWindow(_ first: Date, _ second: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(first, inSameDayAs: second) && abs(first.timeIntervalSince(second)) < maximumGap
    }

    /// Each row keeps its own message/actions, but adjacent surfaces share one
    /// outline. Content views are upright even though the message table is inverted.
    static func exposedCorners(older: Bool, newer: Bool) -> CACornerMask {
        var result: CACornerMask = []
        if !older { result.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner]) }
        if !newer { result.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner]) }
        return result
    }
}
