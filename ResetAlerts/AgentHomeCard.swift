import SwiftUI

struct AgentHomeCard: View {
    let summary: HomeResetSummary
    let now: Date
    let dateColor: Color
    let dateScale: CGFloat

    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                LinenArtwork(name: "Stitched" + summary.provider.rawValue, width: 34)
                    .accessibilityHidden(true)
                StitchedText(value: summary.provider.rawValue, size: 20, heavyStitch: true)
                    .accessibilityAddTraits(.isHeader)
            }

            HStack(alignment: .top, spacing: 22) {
                bankedColumn
                adHocColumn
            }
            .overlay {
                Rectangle()
                    .fill(Linen.seam.opacity(0.42))
                    .frame(width: 1)
                    .padding(.vertical, 2)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }

            if summary.isDelayed {
                Label("Updates delayed", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(Linen.quiet)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { Linen.edge(12) }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var bankedColumn: some View {
        let latestGrant = summary.lastBanked
        let latestDay = latestGrant.flatMap { grantDay($0) }
        if let expiring = summary.banked {
            let offerDay = expiring.id != latestGrant?.id ? grantDay(expiring) : nil
            column("Banked", value: expiring.homeDate(now: now, calendar: calendar),
                   detail: offerDay.map { "Expires · " + $0 + " grant" } ?? "Expires",
                   note: latestDay.map { "Last grant " + $0 })
        } else if let latestGrant {
            let expiry = latestGrant.actionDate.map { "Expired " + shortDate($0) } ?? "Expiry unknown"
            column("Banked", value: latestDay, detail: "Last grant", note: expiry)
        } else {
            column("Banked", detail: summary.isLoading ? "Checking…" : "No offers")
        }
    }

    private func grantDay(_ event: Announcement) -> String? {
        (Announcement.instant(event.announced) ?? Announcement.calendarDay(event.announced)).map(shortDate)
    }

    private func shortDate(_ date: Date) -> String {
        let format = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return date.formatted(calendar.isDate(date, equalTo: now, toGranularity: .year) ? format : format.year())
    }

    @ViewBuilder private var adHocColumn: some View {
        if let event = summary.nextAdHoc ?? summary.watch {
            let time = event.homeTime(in: calendar)
            let next = Announcement.instant(event.start) ?? event.actionDate
            let useQuota = event.kind == .scheduled && !summary.isDelayed && next.map { $0 > now } == true
            let status = event.kind == .watch ? "Possible" : "Next"
            column("Ad hoc", value: event.homeDate(now: now, calendar: calendar),
                   detail: time.map { status + " · " + $0 } ?? status, useQuota: useQuota)
        } else if let reset = summary.lastAdHoc {
            let age = reset.age(at: now, calendar: calendar, compact: true)
            column("Ad hoc", value: age, detail: "Last reset")
        } else {
            column("Ad hoc", detail: summary.isLoading ? "Checking…" : "No resets")
        }
    }

    private func column(_ title: String, value: String? = nil, detail: String, note: String? = nil,
                        useQuota: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Linen.moss)
            StitchedText(value: value ?? "—", size: 28 * dateScale, color: dateColor,
                         serif: true, oneLine: true, heavyStitch: true, raised: true)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Linen.quiet)
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Linen.quiet)
            }
            if useQuota {
                Text("Use quota first")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Linen.moss)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}
