import SwiftUI
import Charts

/// Status and chart colours. Each has a light and a dark value that stays readable as small text (see DesignTests).
enum Tint {
    static let cpu = adaptive(light: (0.03, 0.32, 0.78), dark: (0.52, 0.70, 1.0))
    static let memory = adaptive(light: (0.44, 0.22, 0.76), dark: (0.78, 0.64, 1.0))
    static let network = adaptive(light: (0.0, 0.38, 0.45), dark: (0.2, 0.78, 0.85))
    static let upload = adaptive(light: (0.62, 0.25, 0.03), dark: (1.0, 0.62, 0.45))
    static let good = adaptive(light: (0.04, 0.40, 0.19), dark: (0.25, 0.80, 0.50))
    static let warn = adaptive(light: (0.50, 0.30, 0.0), dark: (1.0, 0.72, 0.25))
    static let bad = adaptive(light: (0.70, 0.10, 0.10), dark: (1.0, 0.56, 0.54))
    static let storage = adaptive(light: (0.66, 0.12, 0.33), dark: (1.0, 0.58, 0.72))
    static let surface = Color(nsColor: NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.055) : .white })
    /// Page background; light grey so white cards stand out.
    static let page = Color(nsColor: NSColor(name: nil) { $0.isDark ? .windowBackgroundColor : NSColor(white: 0.955, alpha: 1) })
    static let all = [cpu, memory, network, upload, good, warn, bad, storage]
    static func level(_ percent: Double?, warn w: Double = 85, bad b: Double = 93) -> Color {
        guard let percent else { return .secondary }
        return percent >= b ? bad : percent >= w ? warn : good
    }
    /// App tile backgrounds: fixed, dark enough for a white letter in both appearances.
    static func forName(_ name: String) -> Color {
        let palette: [(Double, Double, Double)] = [(0.16, 0.38, 0.75), (0.45, 0.28, 0.72), (0.05, 0.42, 0.50), (0.68, 0.30, 0.10), (0.12, 0.45, 0.28),
                                                   (0.70, 0.20, 0.40), (0.30, 0.32, 0.68), (0.38, 0.42, 0.48)]
        let hash = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
        let c = palette[hash % palette.count]
        return Color(red: c.0, green: c.1, blue: c.2)
    }
    private static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) {
            let c = $0.isDark ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}
private extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

extension View {
    /// The one panel style: flat fill, hairline edge.
    func surface(_ radius: CGFloat = 12) -> some View {
        background(Tint.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color(nsColor: .separatorColor)))
    }
    /// `fill` stretches the card to the tallest one in an `EqualHeightRow`.
    func card(_ padding: CGFloat = 16, fill: Bool = false) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading).surface()
    }
}

/// Cards side by side at one height. When they would be too narrow they wrap: four become two by two.
struct EqualHeightRow: Layout {
    static let spacing: CGFloat = 14, minimum: CGFloat = 170
    static func columns(_ count: Int, width: CGFloat) -> Int {
        let fit = max(Int((width + spacing) / (minimum + spacing)), 1)
        return fit >= count ? max(count, 1) : count == 4 && fit == 3 ? 2 : fit
    }
    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (columns: Int, cell: CGFloat, heights: [CGFloat]) {
        let n = Self.columns(subviews.count, width: width), cell = max((width - CGFloat(n - 1) * Self.spacing) / CGFloat(n), 0)
        let heights = stride(from: 0, to: subviews.count, by: n).map { start in
            subviews[start..<min(start + n, subviews.count)].map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }.max() ?? 0
        }
        return (n, cell, heights)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 800, height: 0)).width
        let r = rows(width.isFinite ? width : 800, subviews)
        return CGSize(width: width, height: r.heights.reduce(0, +) + CGFloat(max(r.heights.count - 1, 0)) * Self.spacing)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let r = rows(bounds.width, subviews)
        var y = bounds.minY
        for (row, height) in r.heights.enumerated() {
            for col in 0..<r.columns where row * r.columns + col < subviews.count {
                subviews[row * r.columns + col].place(at: CGPoint(x: bounds.minX + CGFloat(col) * (r.cell + Self.spacing), y: y), proposal: ProposedViewSize(width: r.cell, height: height))
            }
            y += height + Self.spacing
        }
    }
}

extension View {
    /// Mac glass for controls (macOS 26 and later); the standard translucent material before that. Never behind numbers.
    @ViewBuilder func glass(in shape: some Shape) -> some View {
        if #available(macOS 26, *) { glassEffect(.regular.interactive(), in: shape) }
        else { background(.thinMaterial, in: shape).overlay(shape.stroke(Color(nsColor: .separatorColor))) }
    }
}

/// Quick press feedback for remote keys.
struct PressStyle: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(enabled ? 1 : 0.4).scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    /// Turns off every animation below when the app or macOS asks for reduced motion.
    func calm(_ on: Bool) -> some View { transaction { if on { $0.animation = nil; $0.disablesAnimations = true } } }
}

/// Holds the current page in its own view so that Core Animation, not SwiftUI, runs page changes. The old page stays until
/// the new one is built, then the two cross-fade in the compositor at the display's full rate, however busy the app is.
/// The page has its own environment here, so pass everything it needs inside `content`.
struct PageHost<Content: View>: NSViewRepresentable {
    let page: Area
    /// Whether the remote panel is beside the page.
    let panel: Bool
    let animated: Bool
    @ViewBuilder let content: () -> Content

    func makeNSView(context: Context) -> PageContainer {
        let host = NSHostingView(rootView: content())
        host.sizingOptions = []
        let view = PageContainer(host: host)
        view.page = page; view.panel = panel
        return view
    }
    func updateNSView(_ view: PageContainer, context: Context) {
        let turned = view.page != page, slid = view.panel != panel
        view.page = page; view.panel = panel
        if animated && (turned || slid) { view.crossFade() }
        if animated && slid { view.settle(opening: panel) }
        (view.host as? NSHostingView<Content>)?.rootView = content()
    }
}

private struct TurningPage: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True inside `PageHost`, where `Later` may hold back slow content.
    var turningPage: Bool { get { self[TurningPage.self] } set { self[TurningPage.self] = newValue } }
}

/// Lets a page appear before its slowest part is built. That part follows while the page is still fading in.
struct Later<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.turningPage) private var turning
    @State private var ready = false
    var body: some View {
        if ready || !turning { content() }
        else {
            // Two 60 Hz frames: the page has to reach the screen before this blocks the main thread.
            Color.clear.onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.034) { ready = true } }
        }
    }
}

final class PageContainer: NSView {
    let host: NSView
    var page: Area?
    var panel = false
    /// Page width while the panel slides: the final width from the first frame, so the page is laid out once.
    private var heldWidth: CGFloat?
    private var slide = 0
    private static var panelWidth: CGFloat = 244

    init(host: NSView) {
        self.host = host
        super.init(frame: .zero)
        wantsLayer = true; clipsToBounds = true
        addSubview(host)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        let frame = NSRect(x: 0, y: 0, width: heldWidth ?? bounds.width, height: bounds.height)
        if host.frame != frame { host.frame = frame }
    }
    func crossFade() {
        let fade = CATransition()
        fade.type = .fade; fade.duration = 0.22
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer?.add(fade, forKey: "page")
    }
    func settle(opening: Bool) {
        let start = bounds.width
        guard start > 0 else { return }
        slide += 1
        let current = slide
        heldWidth = max(start + (opening ? -Self.panelWidth : Self.panelWidth), 200)
        needsLayout = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.slide == current else { return }
            let moved = abs(self.bounds.width - start)
            if moved > 150 { Self.panelWidth = moved }
            self.heldWidth = nil
            self.needsLayout = true
        }
    }
}

/// Translucent window background: the desktop shows through faintly. macOS makes it solid when Reduce transparency is on.
struct PageBackground: View {
    var body: some View { Behind().overlay(Tint.page.opacity(0.62)) }
    private struct Behind: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = .underWindowBackground; view.blendingMode = .behindWindow; view.state = .followsWindowActiveState
            return view
        }
        func updateNSView(_ view: NSVisualEffectView, context: Context) {}
    }
}

extension String {
    /// Shows a reading the TV didn't report as a dash instead of repeating "Unavailable".
    var dashed: String { replacingOccurrences(of: missing, with: "—") }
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
        .background(color.opacity(0.10), in: Capsule())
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
                .stroke(tint, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth(duration: 0.24), value: value)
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
                            .foregroundStyle(LinearGradient(colors: [color.opacity(0.22), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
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
        .chartPlotStyle { $0.clipped() }
        .chartLegend(.hidden)
        .frame(height: height)
        .padding(.vertical, axis ? 6 : 0)
        .overlay { if history.count < 2 { Text("Collecting samples…").font(.caption).foregroundStyle(.secondary) } }
    }
    var autoDomain: ClosedRange<Double> { Self.fit(history.flatMap { s in keys.compactMap { s.values[$0.0] } }) }
    static func fit(_ all: [Double]) -> ClosedRange<Double> {
        guard let lo = all.min(), let hi = all.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.15, 1)
        return (lo >= 0 ? max(0, lo - pad) : lo - pad)...(hi + pad)
    }
}

/// A small trend line without axes. Drawn directly: a full Chart per tile is most of the cost of a live update.
struct Sparkline: View {
    let history: [Sample]
    let key: String
    let color: Color
    var domain: ClosedRange<Double>?
    var body: some View {
        let points = history.compactMap { s in s.values[key].map { (s.time.timeIntervalSinceReferenceDate, $0) } }
        Canvas { context, size in
            guard points.count > 1, let first = points.first?.0, let last = points.last?.0, last > first else { return }
            let range = domain ?? TrendChart.fit(points.map(\.1)), height = size.height - 2
            let spots = points.map { p in
                CGPoint(x: size.width * (p.0 - first) / (last - first),
                        y: 1 + height * (1 - (min(max(p.1, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)))
            }
            var line = Path()
            line.move(to: spots[0])
            for (a, b) in zip(spots, spots.dropFirst()) {
                let mid = (a.x + b.x) / 2
                line.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height)); area.addLine(to: CGPoint(x: 0, y: size.height)); area.closeSubpath()
            context.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.22), color.opacity(0.02)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line, with: .color(color), lineWidth: 2)
        }
        .overlay { if points.count < 2 { Text("Collecting samples…").font(.caption).foregroundStyle(.secondary) } }
        .accessibilityHidden(true)
    }
}

/// Rebuilds its content only when `value` changes. Live samples arrive every few seconds; without this each one redraws the whole window.
/// `value` must cover everything the content reads directly. Child views that observe the TV themselves still update on their own.
struct Steady<Value: Equatable, Content: View>: View, Equatable {
    let value: Value
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
    static func == (a: Self, b: Self) -> Bool { a.value == b.value }
}

/// Side by side when there is room, stacked when there isn't.
struct FitStack<Content: View>: View {
    var alignment = VerticalAlignment.top
    @ViewBuilder let content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: alignment, spacing: 14) { content }
            VStack(alignment: .leading, spacing: 14) { content }
        }
    }
}

/// Named horizontal bars, each made of one or more coloured parts, with the total at the end.
struct BarRows: View {
    let rows: [(String, [(Double, Color)])]
    let unit: String
    var body: some View {
        let totals = rows.map { $0.1.map(\.0).reduce(0, +) }, top = max(totals.max() ?? 0, 0.001)
        VStack(spacing: 9) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(spacing: 10) {
                    Text(row.0).lineLimit(1).frame(width: 170, alignment: .leading)
                    GeometryReader { g in
                        HStack(spacing: 0) {
                            ForEach(Array(row.1.enumerated()), id: \.offset) { _, part in Rectangle().fill(part.1).frame(width: g.size.width * part.0 / top) }
                        }.clipShape(RoundedRectangle(cornerRadius: 4))
                    }.frame(height: 12)
                    Text(fmt(totals[i], unit, 0)).monospacedDigit().foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                }.font(.callout).accessibilityElement(children: .combine)
            }
        }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var caption: String?
    let symbol: String
    var tint: Color = .secondary
    var history: [Sample] = []
    var key: String?
    var domain: ClosedRange<Double>?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: symbol).foregroundStyle(tint).frame(width: 18).accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
            }
            Text(value.dashed).font(.title.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(value == missing ? .secondary : .primary).accessibilityLabel(value)
                .contentTransition(.numericText()).animation(.smooth(duration: 0.24), value: value)
            if let caption { Text(caption.dashed).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if let key { Sparkline(history: history, key: key, color: tint, domain: domain).frame(height: 42) }
        }.card(fill: true)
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
                Text(value.dashed).fontWeight(value == missing ? .regular : .medium).foregroundStyle(value == missing ? .secondary : .primary)
                    .monospacedDigit().multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityLabel(value)
            }
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 5)
        .overlay(alignment: .top) { Divider() }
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
            .background(tint, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct Empty: View {
    let title: String
    let symbol: String
    var detail: String?
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.secondary)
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
