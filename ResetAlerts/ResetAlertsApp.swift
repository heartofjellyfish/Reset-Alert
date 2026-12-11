import SwiftUI

@main
struct ResetAlertsApp: App {
    @UIApplicationDelegateAdaptor(PushDelegate.self) private var pushDelegate
    @StateObject private var push = PushSettings.shared
    @StateObject private var store = FeedStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ResetTabs()
                .environmentObject(store)
                .environmentObject(push)
                .onChange(of: push.lastArrival) { Task { await store.refresh(force: true) } }
                .task(id: phase) {
                    if phase == .active { await push.activate() }
                }
                .task(id: phase) {
                    guard phase == .active else { return }
                    while !Task.isCancelled {
                        await store.refresh()
                        try? await Task.sleep(for: .seconds(120))
                    }
                }
        }
    }
}

private let accent = Linen.moss

private func mark(_ provider: Provider, size: CGFloat) -> some View {
    LinenArtwork(name: "Stitched" + provider.rawValue, width: size)
        .accessibilityHidden(true)
}

private struct ResetTabs: View {
    private enum Tab: String, CaseIterable {
        case home = "Home", codex = "Codex", claude = "Claude", settings = "Settings"
    }
    @State private var selection = Tab.home
    @State private var visitedTabs: Set<Tab> = [.home]
    @State private var selectedEvent: Announcement?
    @State private var sampleStarted: Date?

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ResetAlertsLinenPreview") {
            _sampleStarted = State(initialValue: .now)
        }
        #endif
    }

    private var openDesignPreview: (() -> Void)? {
        #if DEBUG
        return { sampleStarted = .now; select(.home) }
        #else
        return nil
        #endif
    }
    @EnvironmentObject private var push: PushSettings
    @EnvironmentObject private var store: FeedStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(Tab.allCases, id: \.self) { tab in
                if visitedTabs.contains(tab) {
                    page(tab)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity(selection == tab ? 1 : 0)
                        .allowsHitTesting(selection == tab)
                        .accessibilityHidden(selection != tab)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Tab.allCases, id: \.self) { tab in
                    Button { select(tab) } label: {
                        VStack(spacing: 3) {
                            Group {
                                switch tab {
                                case .claude: mark(.claude, size: 26)
                                case .codex:
                                    LinenArtwork(name: "StitchedCodexTab", width: 26)
                                        .accessibilityHidden(true)
                                case .home:
                                    LinenArtwork(name: "StitchedHomeTab", width: 28)
                                        .saturation(selection == .home ? 1 : 0.22)
                                        .accessibilityHidden(true)
                                case .settings:
                                    Image(systemName: "gearshape")
                                        .font(.system(size: 21, weight: .semibold))
                                        .accessibilityHidden(true)
                                }
                            }
                            .frame(height: 28)
                            StitchedText(value: tab.rawValue, size: 13,
                                         color: selection == tab ? accent : Linen.ink, oneLine: true)
                        }
                        .foregroundStyle(selection == tab ? accent : Linen.ink)
                        .frame(maxWidth: .infinity, minHeight: 53)
                        .background {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Linen.moss.opacity(0.18))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12)
                                        .strokeBorder(Linen.moss.opacity(0.7), lineWidth: 1)
                                }
                                .opacity(selection == tab ? 1 : 0)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection == tab)
                        }
                        .padding(.horizontal, 5)
                        .contentShape(Rectangle())
                        .accessibilityLabel(tab.rawValue)
                    }
                    .accessibilityAddTraits(tab == selection ? .isSelected : [])
                }
            }
            .padding(.top, 7)
            .padding(.horizontal, 5)
            .background { Linen.background }
            .overlay(alignment: .top) { Linen.seamLine }
        }
        .task(id: push.opened?.id) {
            guard let target = push.opened else { return }
            select(target.provider == .claude ? .claude : .codex)
            let event = await store.event(target.id, provider: target.provider)
            guard !Task.isCancelled else { return }
            selectedEvent = event
            push.opened = nil
        }
        .sheet(item: $selectedEvent) { EventDetail(event: $0) }
        .background { Linen.background }
        .preferredColorScheme(.light)
        .tint(accent)
        .buttonStyle(LinenPressStyle())
    }

    private func select(_ tab: Tab) {
        guard tab != selection else { return }
        visitedTabs.insert(tab)
        selectedEvent = nil
        selection = tab
    }

    @ViewBuilder private func page(_ tab: Tab) -> some View {
        switch tab {
        case .home:
            LinenOverview(sampleStarted: $sampleStarted, openAlerts: { select(.settings) })
        case .codex:
            ProviderPage(provider: .codex) { selectedEvent = $0 }
        case .claude:
            ProviderPage(provider: .claude) { selectedEvent = $0 }
        case .settings:
            SettingsPage(openDesignPreview: openDesignPreview)
        }
    }
}

private struct DataCredits: View {
    let providers: [Provider]

    var body: some View {
        if !providers.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { credits }
                VStack(alignment: .leading, spacing: 4) { credits }
            }
            .font(.caption2)
            .foregroundStyle(Linen.quiet)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var credits: some View {
        Group {
            Text("Data")
            ForEach(providers) { provider in
                Link(destination: provider.homepage) {
                    Text(provider.dataSourceName)
                        .underline()
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
        }
    }
}

private struct LinenOverview: View {
    @Binding var sampleStarted: Date?
    let openAlerts: () -> Void
    @EnvironmentObject private var store: FeedStore
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicType
    #if DEBUG
    @State private var sampleWindowUpdated = ProcessInfo.processInfo.arguments.contains("-ResetAlertsRevisedTime")
    @State private var previewState = PreviewState.initial

    @State private var previewInk = PreviewInk.initial
    @State private var previewType = PreviewType.initial

    private enum PreviewInk: String, CaseIterable {
        case chestnut = "Chestnut", moss = "Moss", blue = "Indigo"

        static var initial: Self {
            ProcessInfo.processInfo.arguments.contains("-ResetAlertsMossThread") ? .moss : .chestnut
        }

        var color: Color {
            switch self {
            case .chestnut: Linen.ink
            case .moss: Linen.moss
            case .blue: Color(red: 0.16, green: 0.19, blue: 0.50)
            }
        }
    }

    private enum PreviewType: String, CaseIterable {
        case compact = "Small", standard = "Standard", large = "Large"

        static var initial: Self {
            ProcessInfo.processInfo.arguments.contains("-ResetAlertsLargeThread") ? .large : .standard
        }

        var factor: CGFloat {
            switch self {
            case .compact: 0.83
            case .standard: 1
            case .large: 1.14
            }
        }
    }

    private enum PreviewState: String, CaseIterable {
        case scheduled = "Auto reset", banked = "Banked reset", watching = "Watching"
        case idle = "No announcement", delayed = "Updates delayed"

        static var initial: Self {
            let arguments = ProcessInfo.processInfo.arguments
            guard let index = arguments.firstIndex(of: "-ResetAlertsPreviewState"),
                  arguments.indices.contains(index + 1) else { return .scheduled }
            return Self(rawValue: arguments[index + 1]) ?? .scheduled
        }
    }
    #endif

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Group {
                    if dynamicType.isAccessibilitySize {
                        StitchedText(value: "Reset Alerts", size: 32, serif: true, oneLine: true)
                    } else {
                        ViewThatFits(in: .horizontal) {
                            LinenArtwork(name: "StitchedTitle", width: 226)
                                .accessibilityLabel("Reset Alerts")
                            StitchedText(value: "Reset Alerts", size: 39, serif: true, oneLine: true)
                        }
                    }
                }
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 5)
                Button(action: openAlerts) {
                    LinenArtwork(name: "StitchedBell", width: 40)
                        .frame(width: 44, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Alert settings")
            }
            .padding(.horizontal, 17)
            .frame(minHeight: 89)
            ScrollView {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(spacing: 12) {
                        ForEach(homeSummaries(at: context.date)) { summary in
                            AgentHomeCard(summary: summary, now: context.date,
                                          dateColor: dateThreadColor, dateScale: dateThreadScale)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.bottom, 18)
                }
            }
            .refreshable { await store.refresh(force: true) }
            #if DEBUG
            if sampleStarted != nil {
                HStack {
                    Menu {
                        Picker("State", selection: $previewState) {
                            ForEach(PreviewState.allCases, id: \.self) { state in Text(state.rawValue).tag(state) }
                        }
                        Picker("Thread color", selection: $previewInk) {
                            ForEach(PreviewInk.allCases, id: \.self) { ink in Text(ink.rawValue).tag(ink) }
                        }
                        Picker("Thread size", selection: $previewType) {
                            ForEach(PreviewType.allCases, id: \.self) { size in Text(size.rawValue).tag(size) }
                        }
                    } label: {
                        Text("Preview states")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    Spacer()
                    if previewState == .scheduled {
                        Button { sampleWindowUpdated.toggle() } label: {
                            Text("Change date/time")
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                    }
                    Button { sampleStarted = nil } label: {
                        Text("Live data")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 25)
                .padding(.bottom, 8)
            }
            #endif
        }
    }

    private func homeSummaries(at now: Date) -> [HomeResetSummary] {
        #if DEBUG
        if let sampleStarted { return previewSummaries(started: sampleStarted, now: now) }
        #endif
        return Provider.allCases.map { provider in
            let snapshot = store.snapshots[provider]
            return HomeResetSummary(provider: provider, events: snapshot?.events ?? [],
                                    lastReset: snapshot?.lastReset, now: now,
                                    isDelayed: store.failed.contains(provider),
                                    isLoading: snapshot == nil && !store.failed.contains(provider))
        }
        .sorted(by: HomeResetSummary.isOrderedBefore)
    }

    #if DEBUG
    private func previewSummaries(started: Date, now: Date) -> [HomeResetSummary] {
        let resetDay = calendar.date(byAdding: .day, value: sampleWindowUpdated ? 4 : 1, to: started) ?? started
        let start = calendar.date(bySettingHour: sampleWindowUpdated ? 20 : 21,
                                  minute: sampleWindowUpdated ? 30 : 0, second: 0, of: resetDay)
        let end = start?.addingTimeInterval(sampleWindowUpdated ? 6300 : 7200)
        let summary = "Example announcement for the embroidery preview."
        let target: Provider = ProcessInfo.processInfo.arguments.contains("-ResetAlertsPreviewClaudeAdHoc") ? .claude : .codex
        var events: [Announcement] = []
        if previewState == .scheduled || previewState == .watching {
            events.append(Announcement(id: "adhoc-preview", provider: target,
                kind: previewState == .scheduled ? .scheduled : .watch, announced: started.ISO8601Format(),
                start: start?.ISO8601Format(), end: end?.ISO8601Format(), summary: summary))
        }
        if previewState == .scheduled || previewState == .banked {
            let expiry = calendar.date(byAdding: .day, value: 5, to: started) ?? resetDay
            let date = calendar.dateComponents([.year, .month, .day], from: expiry)
            let expiresOn = String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
            events.append(Announcement(id: "banked-preview", provider: .claude, kind: .banked,
                announced: started.addingTimeInterval(-3 * 86400).ISO8601Format(), expiresOn: expiresOn, summary: summary))
        }
        return Provider.allCases.map { provider in
            let previous = started.addingTimeInterval(-(provider == .codex ? 58 : 91 * 24) * 3600)
            return HomeResetSummary(provider: provider, events: events.filter { $0.provider == provider },
                                    lastReset: LastReset(at: previous.ISO8601Format(), basis: "observed"),
                                    now: now, isDelayed: previewState == .delayed)
        }
        .sorted(by: HomeResetSummary.isOrderedBefore)
    }
    #endif

    private var dateThreadColor: Color {
        #if DEBUG
        if sampleStarted != nil { return previewInk.color }
        #endif
        return Linen.ink
    }

    private var dateThreadScale: CGFloat {
        #if DEBUG
        if sampleStarted != nil { return previewType.factor }
        #endif
        return 1
    }

}

private struct ProviderPage: View {
    let provider: Provider
    let openEvent: (Announcement) -> Void
    @EnvironmentObject private var store: FeedStore

    var body: some View {
        VStack(spacing: 0) {
            LinenHeading(title: provider.rawValue) { mark(provider, size: 40) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if store.failed.contains(provider) {
                        StitchedText(value: "Updates delayed", size: 15, color: Linen.quiet)
                    }
                    if let snapshot = store.snapshots[provider] {
                        if let reset = snapshot.lastReset {
                            TimelineView(.periodic(from: .now, by: 30)) { context in
                                LastResetPanel(reset: reset, now: context.date)
                            }
                        }
                        if snapshot.events.isEmpty {
                            StitchedText(value: "No announcements", size: 17)
                        } else {
                            let events = snapshot.events.sorted { $0.announced > $1.announced }
                            TimelineView(.everyMinute) { context in
                                ResetHistoryTimeline(events: events, now: context.date, openEvent: openEvent)
                            }
                        }
                    } else if !store.failed.contains(provider) {
                        ProgressView()
                    }
                    DataCredits(providers: [provider])
                }
                .padding(.horizontal, 25)
                .padding(.bottom, 16)
            }
            .refreshable { await store.refresh(force: true) }
        }
    }
}

private struct ResetHistoryTimeline: View {
    let events: [Announcement]
    let now: Date
    let openEvent: (Announcement) -> Void

    @Environment(\.calendar) private var calendar
    @ScaledMetric(relativeTo: .caption) private var dateWidth: CGFloat = 62
    @ScaledMetric(relativeTo: .body) private var markerY: CGFloat = 12

    private var dateColumnWidth: CGFloat { min(dateWidth, 106) }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(events) { event in
                let isFirst = event.id == events.first?.id
                let isLast = event.id == events.last?.id
                Button { openEvent(event) } label: {
                    HStack(alignment: .top, spacing: 0) {
                        timestamp(event.announced)
                            .frame(width: dateColumnWidth, alignment: .trailing)
                            .padding(.top, 3)
                        VStack(alignment: .leading, spacing: 5) {
                            StitchedText(value: event.kind.rawValue, size: 19)
                            let summary = event.kind == .applied ? event.post?.text ?? event.summary : event.summary
                            StitchedText(value: summary, size: 15, color: Linen.quiet, bold: false, lineLimit: 3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 28)
                    }
                    .frame(minHeight: 44, alignment: .topLeading)
                    .padding(.bottom, isLast ? 0 : 17)
                    .contentShape(Rectangle())
                }
                .overlay(alignment: .leading) {
                    rail(isFirst: isFirst, isLast: isLast)
                        .padding(.leading, dateColumnWidth + 8)
                }
            }
        }
    }

    private func timestamp(_ raw: String) -> some View {
        let instant = Announcement.instant(raw)
        return VStack(alignment: .trailing, spacing: 2) {
            if let date = instant ?? Announcement.calendarDay(raw) {
                if let relative = relativeAge(of: date, hasTime: instant != nil) {
                    StitchedText(value: relative, size: 13, color: Linen.moss)
                        .accessibilityLabel(date.formatted(date: .abbreviated,
                                                           time: instant == nil ? .omitted : .shortened))
                } else {
                    StitchedText(value: date.formatted(.dateTime.month(.abbreviated).day()),
                                 size: 13, color: Linen.moss)
                    if let instant {
                        StitchedText(value: instant.formatted(date: .omitted, time: .shortened),
                                     size: 11, color: Linen.quiet, bold: false)
                    }
                    if !calendar.isDate(date, equalTo: now, toGranularity: .year) {
                        StitchedText(value: date.formatted(.dateTime.year()), size: 11, color: Linen.quiet, bold: false)
                    }
                }
            } else if !raw.isEmpty {
                StitchedText(value: raw, size: 13, color: Linen.moss)
            }
        }
        .multilineTextAlignment(.trailing)
    }

    private func relativeAge(of date: Date, hasTime: Bool) -> String? {
        let end = hasTime ? now : calendar.startOfDay(for: now)
        guard date <= end else { return nil }
        let age = calendar.dateComponents([.day, .hour, .minute], from: date, to: end)
        guard let days = age.day, days < 7 else { return nil }
        if days > 0 { return "\(days)d ago" }
        if !hasTime { return "Today" }
        if let hours = age.hour, hours > 0 { return "\(hours)h ago" }
        if let minutes = age.minute, minutes > 0 { return "\(minutes)m ago" }
        return "Just now"
    }

    private func rail(isFirst: Bool, isLast: Bool) -> some View {
        Canvas { context, size in
            let x = size.width / 2
            if !isFirst || !isLast {
                var thread = Path()
                thread.move(to: CGPoint(x: x, y: isFirst ? markerY : 0))
                thread.addLine(to: CGPoint(x: x, y: isLast ? markerY : size.height))
                context.stroke(thread, with: .color(Linen.moss.opacity(0.48)), lineWidth: 1)
            }

            let radius: CGFloat = isFirst ? 4 : 3.2
            let marker = Path(ellipseIn: CGRect(x: x - radius, y: markerY - radius,
                                               width: radius * 2, height: radius * 2))
            context.fill(marker, with: .color(isFirst ? Linen.moss : Linen.paper))
            context.stroke(marker, with: .color(Linen.moss), lineWidth: 1)
        }
        .frame(width: 12)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private func displayTime(_ raw: String) -> String {
    Announcement.instant(raw)?.formatted(date: .abbreviated, time: .shortened) ?? raw
}

private struct EventDetail: View {
    let event: Announcement
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            LinenHeading(title: event.provider.rawValue + " reset") {
                Button { dismiss() } label: {
                    StitchedText(value: "Done", size: 16, color: Linen.moss)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    field("Type", event.kind.rawValue)
                    if !event.announced.isEmpty { field("Announced", displayTime(event.announced)) }
                    if let start = event.start { field("Expected", displayTime(start)) }
                    if let end = event.end, end != event.start { field("Window ends", displayTime(end)) }
                    if event.kind == .banked {
                        let expiry = Announcement.calendarDay(event.expiresOn)?
                            .formatted(date: .abbreviated, time: .omitted)
                        field("Use by", expiry ?? "See Usage")
                    }
                    if let audience = event.audience { field("Applies to", audience) }
                    Linen.seamLine
                    StitchedText(value: event.summary, size: 17, bold: false)
                    if let post = event.evidence {
                        ResetEvidence(post: post)
                    }
                    DataCredits(providers: [event.provider])
                }
                .padding(.horizontal, 25)
                .padding(.bottom, 24)
            }
        }
        .background { Linen.background }
    }

    private func field(_ label: String, _ value: String) -> some View {
        LinenField {
            StitchedText(value: label, size: 16)
        } value: {
            StitchedText(value: value, size: 16, color: Linen.quiet, bold: false)
        }
    }
}

private struct SettingsPage: View {
    var openDesignPreview: (() -> Void)?
    @EnvironmentObject private var push: PushSettings

    var body: some View {
        VStack(spacing: 0) {
            LinenHeading(title: "Settings") {}
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    StitchedText(value: "Notifications", size: 22, serif: true)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Provider.allCases) { provider in
                        Toggle(isOn: Binding(
                            get: { push.desired.contains(provider) && !push.denied },
                            set: { value in Task { await push.set(provider, enabled: value) } })) {
                            StitchedText(value: provider.rawValue, size: 17)
                        }
                        .toggleStyle(.switch)
                        .frame(minHeight: 44)
                    }
                    if push.denied {
                        Link(destination: URL(string: UIApplication.openSettingsURLString)!) {
                            StitchedText(value: "Enable in Settings", size: 15, color: Linen.moss)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                    } else if let status = push.status {
                        if status == .connecting {
                            HStack(spacing: 8) {
                                ProgressView()
                                StitchedText(value: status.title, size: 15, color: Linen.moss)
                            }
                            .frame(minHeight: 44)
                        } else {
                            Button { Task { await push.retry() } } label: {
                                StitchedText(value: status.title, size: 15, color: Linen.moss)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                        }
                    }
                    if let openDesignPreview {
                        Linen.seamLine.padding(.vertical, 6)
                        Button(action: openDesignPreview) {
                            StitchedText(value: "Design preview ↗", size: 16, color: Linen.moss)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                    }
                }
                .padding(.horizontal, 25)
                .padding(.bottom, 16)
            }
        }
    }
}
