import SwiftUI

enum Linen {
    static let paper = Color(red: 0.969, green: 0.922, blue: 0.837)
    static let ink = Color(red: 0.207, green: 0.122, blue: 0.069)
    static let quiet = Color(red: 0.350, green: 0.255, blue: 0.164)
    static let moss = Color(red: 0.211, green: 0.307, blue: 0.116)
    static let brass = Color(red: 0.523, green: 0.329, blue: 0.074)
    static let seam = Color(red: 0.588, green: 0.465, blue: 0.290)

    static var background: some View {
        GeometryReader { geometry in
            let section = geometry.size.width * 281 / 770
            let copies = section > 0 ? Int(ceil(geometry.size.height / section)) + 1 : 0
            VStack(spacing: 0) {
                ForEach(0..<copies, id: \.self) { index in
                    Image("LinenFabric")
                        .resizable()
                        .frame(width: geometry.size.width, height: section)
                        .scaleEffect(x: 1, y: index.isMultiple(of: 2) ? 1 : -1)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            .clipped()
        }
        .background(paper)
        .accessibilityHidden(true)
        .ignoresSafeArea()
    }

    static var seamLine: some View {
        Rectangle()
            .strokeBorder(seam.opacity(0.75), style: StrokeStyle(lineWidth: 0.55, dash: [3.4, 2.3]))
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    static func edge(_ radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius)
            .strokeBorder(seam.opacity(0.85), style: StrokeStyle(lineWidth: 0.8, lineCap: .round, dash: [4, 2.2]))
            .accessibilityHidden(true)
    }

}

struct LinenPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.65 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion || configuration.isPressed ? nil : .easeOut(duration: 0.16),
                       value: configuration.isPressed)
    }
}

struct StitchedText: View {
    let value: String
    var size: CGFloat
    var color = Linen.ink
    var serif = false
    var bold = true
    var oneLine = false
    var heavyStitch = false
    var raised = false
    var lineLimit: Int?

    @ScaledMetric(relativeTo: .body) private var bodySize = 17
    @Environment(\.multilineTextAlignment) private var alignment

    var body: some View {
        let points = size * bodySize / 17
        let weight: UIFont.Weight = heavyStitch ? .heavy : (bold ? .semibold : .regular)
        let textAlignment: NSTextAlignment = switch alignment {
        case .leading: .natural
        case .center: .center
        case .trailing: .right
        }
        StitchedLabel(value: value, points: points, color: UIColor(color), style: serif ? .serif : .default,
                      weight: weight, lineLimit: oneLine ? 1 : lineLimit, alignment: textAlignment, raised: raised)
            .fixedSize(horizontal: false, vertical: true)
            .shadow(color: Linen.ink.opacity(raised ? 0.54 : 0.38),
                    radius: raised ? 0.65 : (points >= 24 ? 0.40 : 0.18),
                    y: raised ? 1.05 : (points >= 24 ? 0.85 : 0.25))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(value)
            .accessibilityAddTraits(.isStaticText)
    }
}

struct LinenArtwork: View {
    let name: String
    let width: CGFloat

    var body: some View {
        Image(name)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: width)
    }
}

struct LinenField<Label: View, Value: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ViewBuilder var label: Label
    @ViewBuilder var value: Value

    var body: some View {
        if dynamicType.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 3) {
                label
                value
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            LabeledContent {
                value.multilineTextAlignment(.trailing)
            } label: {
                label
            }
        }
    }
}

struct LinenHeading<Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            StitchedText(value: title, size: 38, serif: true, oneLine: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, 25)
        .padding(.top, 19)
        .padding(.bottom, 21)
    }
}
