import SwiftUI

struct ResetEvidence: View {
    let post: ResetPost
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    #if DEBUG
    @State private var expanded = ProcessInfo.processInfo.arguments.contains("-ResetAlertsExpandSources")
    #else
    @State private var expanded = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack {
                    Label(post.sourceLabel, systemImage: "quote.opening")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Linen.moss)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded {
                ResetPostCard(post: post)
                    .transition(.opacity)
            }
        }
    }
}

struct ResetPostCard: View {
    let post: ResetPost
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if dynamicType.isAccessibilitySize {
                author
                openLink
            } else {
                HStack(alignment: .top, spacing: 8) {
                    author
                    Spacer(minLength: 4)
                    openLink
                }
            }
            if let text = post.text, !text.isEmpty {
                if post.isExcerpt == true {
                    Text("Excerpt").font(.caption2.weight(.medium)).foregroundStyle(Linen.quiet)
                }
                Text(verbatim: text)
                    .font(.callout)
                    .lineSpacing(3)
                    .textSelection(.enabled)
            } else {
                Text("Original text unavailable here")
                    .font(.caption).foregroundStyle(Linen.quiet)
            }
            if let postedAt = Announcement.instant(post.postedAt) {
                Text(Announcement.formattedLocalTime(postedAt))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(Linen.quiet)
            }
        }
        .foregroundStyle(Linen.ink)
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Linen.paper.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
        .overlay { Linen.edge(9) }
    }
    private var author: some View {
        HStack(alignment: .top, spacing: 9) {
            if let name = post.author ?? post.handle {
                Text(String(name.prefix(1)).uppercased())
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .foregroundStyle(Linen.moss)
                    .frame(width: 28, height: 28)
                    .background(Linen.moss.opacity(0.11), in: Circle())
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(post.author ?? post.handle.map { "@" + $0 } ?? post.sourceLabel)
                    .font(.subheadline.weight(.semibold))
                if let handle = post.handle, post.author != nil {
                    Text("@" + handle)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Linen.quiet)
                }
            }
        }
    }

    @ViewBuilder private var openLink: some View {
        if let link = post.url, link.scheme == "https" {
            Link(destination: link) {
                Text(post.openLabel + " ↗")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Linen.moss)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
    }

}

struct LastResetPanel: View {
    let reset: LastReset
    let now: Date
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(reset.title, systemImage: "clock")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Linen.moss)
            StitchedText(value: reset.age(at: now, calendar: calendar), size: 28, serif: true, oneLine: true, heavyStitch: true, raised: true)
            Text(reset.localTime)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Linen.quiet)
            if let audience = reset.audience {
                Text(audience).font(.caption).foregroundStyle(Linen.quiet)
            }
            if let post = reset.evidence {
                ResetEvidence(post: post)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .overlay { Linen.edge(10) }
    }
}
