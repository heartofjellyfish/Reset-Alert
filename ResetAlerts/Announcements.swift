import Foundation
import SwiftUI

enum Provider: String, CaseIterable, Codable, Identifiable {
    case codex = "Codex", claude = "Claude"
    var id: Self { self }
    var domain: String { self == .claude ? "clauderesets.com" : "codex-reset.com" }
    var dataSourceName: String { self == .claude ? "Claude Resets" : "Codex Reset" }
    var homepage: URL { URL(string: "https://" + domain)! }
}

struct ResetPost: Codable {
    let url: URL?
    var handle: String?
    var author: String?
    var postedAt: String?
    var text: String?
    var isExcerpt: Bool?

    private var host: String { url?.host?.lowercased() ?? "" }

    var isX: Bool {
        ["x.com", "www.x.com", "twitter.com", "www.twitter.com"].contains(host)
    }

    var publisher: String? {
        if host == "openai.com" || host.hasSuffix(".openai.com") { return "OpenAI" }
        if host == "anthropic.com" || host.hasSuffix(".anthropic.com") || host == "support.claude.com" {
            return "Anthropic"
        }
        return nil
    }

    var isDataCollector: Bool {
        Provider.allCases.contains { host == $0.domain || host == "www." + $0.domain }
    }

    var sourceLabel: String {
        if isX { return "X post" }
        if let publisher { return publisher }
        return "Source"
    }

    var openLabel: String {
        if isX { return "View on X" }
        if let publisher { return "Open " + publisher }
        return "Open source"
    }
}

struct LastReset: Codable {
    let at: String
    let basis: String
    var scope: String?
    var audience: String?
    var eventID: String?
    var post: ResetPost?
    var source: URL?

    var title: String { scope == "global" ? "Last global reset" : "Last applied reset" }

    func age(at now: Date, calendar: Calendar, compact: Bool = false) -> String {
        if let exact = Announcement.instant(at) {
            let minutes = Int(max(0, now.timeIntervalSince(exact)) / 60)
            if minutes == 0 { return "Just now" }
            if minutes < 60 {
                if compact { return "\(minutes)m ago" }
                return minutes == 1 ? "1 minute ago" : "\(minutes) minutes ago"
            }
            if minutes < 72 * 60 {
                let hours = minutes / 60
                if compact { return "\(hours)h ago" }
                return hours == 1 ? "1 hour ago" : "\(hours) hours ago"
            }
            let days = minutes / (24 * 60)
            return compact ? "\(days)d ago" : "\(days) days ago"
        }
        if let day = Announcement.calendarDay(at) {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: day),
                                               to: calendar.startOfDay(for: now)).day ?? 0
            if days == 0 { return "Today" }
            if days == 1 { return "Yesterday" }
            if days > 1 { return compact ? "\(days)d ago" : "\(days) days ago" }
        }
        return at
    }

    var localTime: String {
        let stamp = Announcement.instant(at).map { Announcement.formattedLocalTime($0) }
            ?? Announcement.calendarDay(at)?.formatted(date: .abbreviated, time: .omitted) ?? at
        switch basis {
        case "observed": return "Observed " + stamp
        case "reported": return "Reported " + stamp
        default: return stamp
        }
    }

    var evidence: ResetPost? {
        let candidate = post ?? source.map { ResetPost(url: $0) }
        return candidate?.isDataCollector == true ? nil : candidate
    }
}

struct Announcement: Identifiable, Codable {
    enum Kind: String, Codable {
        case watch = "Reset watch", scheduled = "Auto reset", banked = "Banked reset", applied = "Reset applied"
    }
    let id: String
    let provider: Provider
    let kind: Kind
    let announced: String
    var start: String?
    var end: String?
    var expiresOn: String?
    let summary: String
    var excerpt: String?
    var audience: String?
    var source: URL?
    var post: ResetPost?

    var evidence: ResetPost? {
        let candidate = post ?? source.map { ResetPost(url: $0, text: excerpt, isExcerpt: excerpt != nil) }
        return candidate?.isDataCollector == true ? nil : candidate
    }

    static func instant(_ text: String?) -> Date? {
        guard let text else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    static func formattedLocalTime(_ date: Date) -> String {
        let stamp = date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        return TimeZone.autoupdatingCurrent.abbreviation(for: date).map { stamp + " " + $0 } ?? stamp
    }

    static func calendarDay(_ text: String?) -> Date? {
        guard let text, text.count == 10 else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: text)
    }

    var actionDate: Date? {
        switch kind {
        case .banked: return Self.calendarDay(expiresOn)
        case .scheduled, .watch: return Self.instant(end) ?? Self.instant(start)
        case .applied: return nil
        }
    }

    func priority(now: Date) -> Int {
        switch kind {
        case .scheduled, .watch:
            return actionDate.map { $0 >= now ? 0 : 2 } ?? 1
        case .banked:
            guard let actionDate else { return 1 }
            return actionDate >= Calendar.current.startOfDay(for: now) ? 0 : 5
        case .applied: return 4
        }
    }

    func homeDate(now: Date, calendar: Calendar) -> String {
        let target = kind == .banked ? Self.calendarDay(expiresOn) : Self.instant(start) ?? Self.instant(end)
        if let target {
            if calendar.isDate(target, inSameDayAs: now) { return "Today" }
            if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
               calendar.isDate(target, inSameDayAs: tomorrow) { return "Tomorrow" }
            return target.formatted(.dateTime.month(.abbreviated).day())
        }
        switch kind {
        case .banked: return "Expiry not announced"
        case .watch: return "Being watched"
        case .scheduled: return "Time pending"
        case .applied: return "Reset applied"
        }
    }

    func homeTime(in calendar: Calendar) -> String? {
        if kind == .banked { return nil }
        guard let start = Self.instant(start) else {
            return Self.instant(end).map { "By " + $0.formatted(date: .omitted, time: .shortened) }
        }
        let formatter = DateIntervalFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.timeStyle = .short
        if let end = Self.instant(end), end > start {
            if calendar.isDate(start, inSameDayAs: end) {
                let startsOnHour = calendar.component(.minute, from: start) == 0
                let endsOnHour = calendar.component(.minute, from: end) == 0
                formatter.dateTemplate = startsOnHour && endsOnHour ? "j" : "jm"
            } else {
                formatter.dateStyle = .short
            }
            return formatter.string(from: start, to: end)
        }
        formatter.dateStyle = .none
        return formatter.string(from: start, to: start)
    }

}

private struct OverviewResponse: Decodable {
    struct Feed: Decodable {
        let provider: Provider
        let checked: String?
        let state: String
        let events: [Announcement]
        let lastReset: LastReset?
    }
    let providers: [Feed]
}

@MainActor
final class FeedStore: ObservableObject {
    struct Snapshot: Codable {
        let checked: Date
        let events: [Announcement]
        let lastReset: LastReset?
    }
    @Published private(set) var snapshots: [Provider: Snapshot] = [:]
    @Published private(set) var failed = Set<Provider>()
    private var inFlight = false
    private var nextCheck = Date.distantPast

    init() {
        for p in Provider.allCases {
            if let data = UserDefaults.standard.data(forKey: p.domain) {
                snapshots[p] = try? JSONDecoder().decode(Snapshot.self, from: data)
            }
        }
    }

    func refresh(force: Bool = false) async {
        guard !inFlight, force || Date() >= nextCheck else { return }
        inFlight = true
        nextCheck = Date().addingTimeInterval(60)
        defer { inFlight = false }
        do {
            let endpoint = URL(string: "https://reset-alerts-api.liuqi627.workers.dev/v1/overview")!
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: endpoint, timeoutInterval: 15))
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
            let overview = try JSONDecoder().decode(OverviewResponse.self, from: data)
            var delayed = Set(Provider.allCases)
            for feed in overview.providers {
                guard let checked = Announcement.instant(feed.checked) else { continue }
                let snapshot = Snapshot(checked: checked, events: feed.events, lastReset: feed.lastReset)
                if let data = try? JSONEncoder().encode(snapshot) {
                    UserDefaults.standard.set(data, forKey: feed.provider.domain)
                }
                snapshots[feed.provider] = snapshot
                if feed.state == "ok" { delayed.remove(feed.provider) }
            }
            failed = delayed
        } catch {
            if !Task.isCancelled { failed = Set(Provider.allCases) }
        }
    }

    func event(_ id: String, provider: Provider) async -> Announcement? {
        struct Detail: Decodable { let event: Announcement }
        let base = URL(string: "https://reset-alerts-api.liuqi627.workers.dev/v1/events")!
        if !id.contains("/"), let (data, _) = try? await URLSession.shared.data(for:
            URLRequest(url: base.appendingPathComponent(id), timeoutInterval: 8)),
            let detail = try? JSONDecoder().decode(Detail.self, from: data), detail.event.id == id {
            return detail.event
        }
        return snapshots[provider]?.events.first { $0.id == id }
    }


}
