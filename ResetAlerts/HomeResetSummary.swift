import Foundation

/// Keeps the banked offer and the ad hoc reset independent, even when both
/// are available for the same agent.
struct HomeResetSummary: Identifiable {
    let provider: Provider
    let lastAdHoc: LastReset?
    let lastBanked: Announcement?
    let nextAdHoc: Announcement?
    let banked: Announcement?
    let watch: Announcement?
    let isDelayed: Bool
    let isLoading: Bool

    var id: Provider { provider }

    init(provider: Provider, events: [Announcement], lastReset: LastReset?, now: Date,
         isDelayed: Bool = false, isLoading: Bool = false) {
        self.provider = provider
        self.lastAdHoc = lastReset
        self.isDelayed = isDelayed
        self.isLoading = isLoading

        self.lastBanked = Self.latest(events.filter { $0.kind == .banked })
        let active = events.filter { $0.priority(now: now) <= 1 }
        self.nextAdHoc = Self.nearest(active.filter { $0.kind == .scheduled })
        self.watch = Self.nearest(active.filter { $0.kind == .watch })
        self.banked = Self.nearest(active.filter { $0.kind == .banked && $0.actionDate != nil })
    }

    var primary: Announcement? {
        if let nextAdHoc { return nextAdHoc }
        return banked ?? watch
    }

    private var actionRank: Int {
        if nextAdHoc != nil { return 0 }
        if banked != nil { return 1 }
        if watch != nil { return 2 }
        return 3
    }

    static func isOrderedBefore(_ lhs: Self, _ rhs: Self) -> Bool {
        if lhs.actionRank != rhs.actionRank { return lhs.actionRank < rhs.actionRank }
        if let left = lhs.primary, let right = rhs.primary {
            if actionTime(left) != actionTime(right) { return actionTime(left) < actionTime(right) }
            if left.announced != right.announced { return left.announced > right.announced }
        }
        return lhs.provider == .codex && rhs.provider != .codex
    }

    private static func actionTime(_ event: Announcement) -> Date {
        if event.kind == .scheduled, let start = Announcement.instant(event.start) { return start }
        return event.actionDate ?? .distantFuture
    }

    private static func nearest(_ events: [Announcement]) -> Announcement? {
        events.min { lhs, rhs in
            let left = actionTime(lhs), right = actionTime(rhs)
            if left != right { return left < right }
            if lhs.announced != rhs.announced { return lhs.announced > rhs.announced }
            return lhs.id < rhs.id
        }
    }

    private static func latest(_ events: [Announcement]) -> Announcement? {
        events.filter { !$0.announced.isEmpty }.max { lhs, rhs in
            if lhs.announced != rhs.announced { return lhs.announced < rhs.announced }
            return lhs.id < rhs.id
        }
    }
}
