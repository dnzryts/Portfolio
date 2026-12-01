import SwiftUI
import Charts
import UIKit

// MARK: - Logo (the same mark as the Android app: a ring with a rising line)

struct LogoMark: View {
    var size: CGFloat = 44
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: [Color(argb: 0xFF4F6BEF), Color(argb: 0xFF7B5CE0)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle()
                .trim(from: 0.06, to: 0.90)
                .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                .rotationEffect(.degrees(-60))
                .frame(width: size * 0.6, height: size * 0.6)
            Path { p in
                let s = size * 0.6, o = size * 0.2
                p.move(to: CGPoint(x: o + s * 0.12, y: o + s * 0.72))
                p.addLine(to: CGPoint(x: o + s * 0.38, y: o + s * 0.46))
                p.addLine(to: CGPoint(x: o + s * 0.56, y: o + s * 0.6))
                p.addLine(to: CGPoint(x: o + s * 0.86, y: o + s * 0.26))
            }
            .stroke(Color(argb: 0xFF4CD787), style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Cards and buttons

struct CardBox<Content: View>: View {
    @Environment(\.pal) var pal
    var padding: CGFloat = 20
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(pal.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

struct CircleIconButton: View {
    @Environment(\.pal) var pal
    let icon: String
    var filled = false
    var tint: Color? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(filled ? pal.onAccent : (tint ?? pal.accent))
                .frame(width: 44, height: 44)
                .background(filled ? pal.accent : pal.card2, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

/// ↻ with a ring that fills as prices arrive.
struct RefreshButton: View {
    @Environment(\.pal) var pal
    @EnvironmentObject var store: Store
    var body: some View {
        Button {
            Task { await store.refresh() }
        } label: {
            ZStack {
                Circle().fill(pal.card2)
                Circle().stroke(pal.outline, lineWidth: 2.5).padding(3)
                if store.busy {
                    Circle()
                        .trim(from: 0, to: store.total > 0 ? max(0.05, CGFloat(store.done) / CGFloat(store.total)) : 0.15)
                        .stroke(pal.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(3)
                        .animation(.easeOut(duration: 0.3), value: store.done)
                }
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(pal.text)
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .disabled(store.busy)
    }
}

struct Chip: View {
    @Environment(\.pal) var pal
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16).padding(.vertical, 9)
                .foregroundStyle(selected ? pal.onAccent : pal.text)
                .background(selected ? pal.accent : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(selected ? Color.clear : pal.outline, lineWidth: 1.2))
        }
        .buttonStyle(.plain)
    }
}

struct PillButton: View {
    @Environment(\.pal) var pal
    let title: String
    var primary = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(primary ? pal.onAccent : pal.accent)
                .background(primary ? pal.accent : pal.accent.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Page header

struct PageHeader: View {
    @Environment(\.pal) var pal
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    let title: String
    var greeting = false
    var onAdd: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if greeting {
                HStack(spacing: 14) {
                    LogoMark(size: 44)
                    Text(settings.greeting + " 👋").font(.title3.weight(.medium)).foregroundStyle(pal.text)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 34, weight: .bold)).foregroundStyle(pal.text)
                    Text(store.updatedLine).font(.subheadline).foregroundStyle(pal.sub)
                }
                Spacer(minLength: 8)
                CircleIconButton(icon: settings.privacy ? "eye.slash" : "eye") { settings.privacy.toggle() }
                RefreshButton()
                if let onAdd = onAdd { CircleIconButton(icon: "plus", filled: true, action: onAdd) }
            }
        }
        .padding(.top, 8)
    }
}

// MARK: - Charts

struct ChartPoint: Identifiable {
    let day: Int
    let v: Double
    var id: Int { day }
    var date: Date { Day.date(day) }
}

struct Sparkline: Shape {
    let values: [Double]
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard values.count > 1, let lo = values.min(), let hi = values.max() else { return p }
        let span = max(hi - lo, 1e-9)
        for (i, v) in values.enumerated() {
            let pt = CGPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(values.count - 1),
                             y: r.maxY - r.height * CGFloat((v - lo) / span))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

/// Line + soft area chart with range buttons (1M … All).
struct RangeChart: View {
    @Environment(\.pal) var pal
    @EnvironmentObject var settings: Settings
    let series: [(Int, Double)]
    var color: Color? = nil
    var money = true
    @State var range = 2

    private static let ranges: [(String, Int)] = [("1M", 31), ("6M", 183), ("1Y", 365), ("3Y", 1095), ("All", 100000)]

    var body: some View {
        let pts = visiblePoints
        let lo = pts.map(\.v).min() ?? 0, hi = pts.map(\.v).max() ?? 1
        let pad = max((hi - lo) * 0.08, hi * 0.002)
        let up = (pts.last?.v ?? 0) >= (pts.first?.v ?? 0)
        let line = color ?? (up ? pal.green : pal.red)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(0..<RangeChart.ranges.count, id: \.self) { i in
                    Chip(title: RangeChart.ranges[i].0, selected: range == i) { range = i }
                }
            }
            if pts.count < 2 {
                Text("Not enough price history yet. Pull down to update prices.")
                    .font(.subheadline).foregroundStyle(pal.sub).frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Chart(pts) { p in
                    AreaMark(x: .value("Date", p.date), yStart: .value("Low", lo - pad), yEnd: .value("Value", p.v))
                        .foregroundStyle(LinearGradient(colors: [line.opacity(0.28), line.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Date", p.date), y: .value("Value", p.v))
                        .foregroundStyle(line)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineJoin: .round))
                }
                .chartYScale(domain: (lo - pad)...(hi + pad))
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine().foregroundStyle(pal.grid)
                        AxisValueLabel {
                            Text(axisText(v.as(Double.self) ?? 0)).foregroundStyle(pal.sub)
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel(format: dateStyle).foregroundStyle(pal.sub)
                    }
                }
                .frame(height: 210)
                if let ch = change(pts) {
                    Text(changeLabel(pts) + Fmt.pct(ch))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(pal.change(ch))
                }
            }
        }
    }

    private var dateStyle: Date.FormatStyle {
        range <= 1 ? Date.FormatStyle.dateTime.day().month(.abbreviated) : Date.FormatStyle.dateTime.month(.abbreviated).year(.twoDigits)
    }

    private func axisText(_ d: Double) -> String { money ? Fmt.short(d) : String(format: "%.0f", d) }

    private func change(_ pts: [ChartPoint]) -> Double? {
        guard let f = pts.first, let l = pts.last, f.v > 0 else { return nil }
        return (l.v / f.v - 1) * 100
    }

    private func changeLabel(_ pts: [ChartPoint]) -> String {
        let r = RangeChart.ranges[range].0
        if r == "All", let f = pts.first { return "Since " + Day.label(f.day) + ": " }
        return "Over " + r + ": "
    }

    private var visiblePoints: [ChartPoint] {
        guard let last = series.last?.0 else { return [] }
        let from = last - RangeChart.ranges[range].1
        var pts = series.filter { $0.0 >= from }.map { ChartPoint(day: $0.0, v: $0.1) }
        // thin long series so the chart stays smooth
        if pts.count > 400 {
            let step = Double(pts.count) / 400
            pts = (0..<400).map { pts[Int(Double($0) * step)] } + [pts[pts.count - 1]]
        }
        return pts
    }
}

// MARK: - Rows

struct StatRow: View {
    @Environment(\.pal) var pal
    let label: String
    let value: String
    var color: Color? = nil
    var body: some View {
        HStack {
            Text(label).foregroundStyle(pal.sub)
            Spacer()
            Text(value).fontWeight(.semibold).foregroundStyle(color ?? pal.text).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

struct SectionTitle: View {
    @Environment(\.pal) var pal
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.footnote.weight(.bold)).tracking(1.5).foregroundStyle(pal.sub).padding(.leading, 4)
    }
}

// MARK: - Share sheet

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

extension View {
    /// The app's page look: background colour, side padding and room for the floating menu.
    func pageStyle() -> some View {
        self.padding(.horizontal, 16).padding(.bottom, 24)
    }
}
