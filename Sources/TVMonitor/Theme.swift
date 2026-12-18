import SwiftUI
import Charts

enum Tint {
    static let cpu = Color(red: 0.36, green: 0.55, blue: 1.0)
    static let memory = Color(red: 0.69, green: 0.45, blue: 1.0)
    static let network = Color(red: 0.2, green: 0.78, blue: 0.85)
    static let upload = Color(red: 1.0, green: 0.55, blue: 0.35)
    static let good = Color(red: 0.2, green: 0.78, blue: 0.45)
    static let warn = Color(red: 1.0, green: 0.7, blue: 0.2)
    static let bad = Color(red: 1.0, green: 0.36, blue: 0.36)
    static let storage = Color(red: 0.98, green: 0.45, blue: 0.62)
    static func level(_ percent: Double?, warn w: Double = 70, bad b: Double = 88) -> Color {
        guard let percent else { return .secondary }
        return percent >= b ? bad : percent >= w ? warn : good
    }
    static func forName(_ name: String) -> Color {
        let palette: [Color] = [cpu, memory, network, upload, good, storage, .indigo, .teal, .orange, .pink]
        let hash = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
        return palette[hash % palette.count]
    }
}

struct CardModifier: ViewModifier {
    var padding: CGFloat = 18
    func body(content: Content) -> some View {
        content.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.08)))
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
    }
}
extension View {
    func card(_ padding: CGFloat = 18) -> some View { modifier(CardModifier(padding: padding)) }
}

struct Pill: View {
    let text: String
    var color: Color = .secondary
    var symbol: String?
    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).imageScale(.small) } else { Circle().fill(color).frame(width: 7, height: 7) }
            Text(text).lineLimit(1)
        }
        .font(.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 4)
        .foregroundStyle(color == .secondary ? Color.secondary : color)
        .background(color.opacity(0.14), in: Capsule())
    }
}

struct Ring: View {
    let value: Double?
    let tint: Color
    var width: CGFloat = 9
    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.15), lineWidth: width)
            Circle().trim(from: 0, to: CGFloat(min(max((value ?? 0) / 100, 0), 1)))
                .stroke(AngularGradient(colors: [tint.opacity(0.6), tint], center: .center), style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth(duration: 0.6), value: value)
        }
    }
}

struct SectionTitle: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let symbol { Image(systemName: symbol).foregroundStyle(.secondary) }
            Text(title).font(.headline)
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
    }
}

/// Gradient area chart of one or more history keys.
struct TrendChart: View {
    let history: [Sample]
    let keys: [(String, Color)]
    var height: CGFloat = 120
    var domain: ClosedRange<Double>?
    var unit = ""
    var axis = true
    var body: some View {
        let range = domain ?? autoDomain
        Chart {
            ForEach(keys, id: \.0) { key, color in
                ForEach(history) { s in
                    if let v = s.values[key] {
                        AreaMark(x: .value("Time", s.time), yStart: .value(key, range.lowerBound), yEnd: .value(key, min(max(v, range.lowerBound), range.upperBound)), series: .value("Series", key))
                            .foregroundStyle(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Time", s.time), y: .value(key, v), series: .value("Series", key))
                            .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2))
                            .interpolationMethod(.monotone)
                    }
                }
            }
        }
        .chartYScale(domain: range)
        .chartXAxis(axis ? .automatic : .hidden)
        .chartYAxis {
            if axis { AxisMarks(position: .leading) { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(fmt(d, unit, 0)) } } } }
        }
        .chartLegend(.hidden)
        .frame(height: height)
        .clipped()
        .overlay { if history.count < 2 { Text("Collecting samples…").font(.caption).foregroundStyle(.secondary) } }
    }
    var autoDomain: ClosedRange<Double> {
        let all = history.flatMap { s in keys.compactMap { s.values[$0.0] } }
        guard let lo = all.min(), let hi = all.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.15, 1)
        return (lo >= 0 ? max(0, lo - pad) : lo - pad)...(hi + pad)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var caption: String?
    let symbol: String
    let tint: Color
    var history: [Sample] = []
    var key: String?
    var domain: ClosedRange<Double>?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: symbol).font(.callout.weight(.semibold)).foregroundStyle(tint)
                    .frame(width: 28, height: 28).background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
            }
            Text(value).font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            if let caption { Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if let key { TrendChart(history: history, keys: [(key, tint)], height: 42, domain: domain, axis: false) }
        }.card(16)
    }
}

struct Row: View {
    let label: String
    let value: String
    var note: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).foregroundStyle(.secondary)
                Spacer(minLength: 16)
                Text(value).fontWeight(.medium).monospacedDigit().multilineTextAlignment(.trailing).textSelection(.enabled)
            }
            if let note { Text(note).font(.caption).foregroundStyle(.tertiary) }
        }.padding(.vertical, 3)
    }
}

struct AppTile: View {
    let name: String
    let package: String
    var size: CGFloat = 34
    var body: some View {
        let tint = Tint.forName(package)
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.46, weight: .bold, design: .rounded)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [tint, tint.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
    }
}

struct Empty: View {
    let title: String
    let symbol: String
    var detail: String?
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.tertiary)
            Text(title).font(.headline)
            if let detail { Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420) }
        }.frame(maxWidth: .infinity).padding(30)
    }
}

/// Collapsible raw values for people who want them; never the primary display.
struct TechnicalDetails: View {
    let pairs: [(String, String)]
    var body: some View {
        DisclosureGroup("Technical details") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(pairs.enumerated()), id: \.offset) { _, p in
                    HStack(alignment: .firstTextBaseline) {
                        Text(p.0).foregroundStyle(.secondary)
                        Spacer()
                        Text(p.1).multilineTextAlignment(.trailing)
                    }.font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
            }.padding(.top, 6)
        }.font(.callout)
    }
}
