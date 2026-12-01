import SwiftUI

/// One card in the Dashboard stack.
struct Summary: Identifiable {
    let id: String
    let title: String
    let emoji: String
    let assets: [Asset]
    var loan = false
    var gradient: [Color] = Palette.cardGradients[0]
}

extension Store {
    /// All, each type, cash & deposits, other assets, loans and platforms — like the Android card stack.
    var summaries: [Summary] {
        var out: [Summary] = []
        let all = visible(nil)
        out.append(Summary(id: "all", title: "All investments", emoji: "🌐", assets: all))
        let types: [(Int, String, String)] = [(AT.ulip, "SBI Life ULIP", "🛡️"), (AT.mf, "Mutual funds", "📊"), (AT.stock, "Stocks", "📈")]
        for t in types {
            let l = visible(t.0).filter { $0.held }
            if !l.isEmpty { out.append(Summary(id: "t\(t.0)", title: t.1, emoji: t.2, assets: l)) }
        }
        let cashKinds: Set<String> = ["Fixed deposit", "Recurring deposit", "PPF", "EPF", "Savings / cash"]
        let other = visible(AT.other)
        let cash = other.filter { cashKinds.contains($0.kind) }
        let rest = other.filter { !cashKinds.contains($0.kind) }
        if !cash.isEmpty { out.append(Summary(id: "cash", title: "Cash & deposits", emoji: "🏦", assets: cash)) }
        if !rest.isEmpty { out.append(Summary(id: "other", title: "Other assets", emoji: "💎", assets: rest)) }
        if !loans.isEmpty { out.append(Summary(id: "loans", title: "Loans", emoji: "🏠", assets: loans, loan: true)) }
        let ps = platforms
        if ps.count > 1 {
            for p in ps { out.append(Summary(id: "p" + p, title: p, emoji: "🏷️", assets: visiblePlatform(p))) }
        }
        for i in out.indices { out[i].gradient = Palette.cardGradients[i % Palette.cardGradients.count] }
        return out
    }
}

struct DashboardView: View {
    @Environment(\.pal) var pal
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @Binding var showAdd: Bool
    @State var index = 0

    var body: some View {
        let cards = store.summaries
        let current = cards[min(index, cards.count - 1)]
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: "Dashboard", greeting: true) { showAdd = true }
                if store.owners.count > 1 || store.mixed { ProfileMenu() }
                if store.assets.isEmpty {
                    EmptyDashboard(showAdd: $showAdd)
                } else {
                    CardStackView(cards: cards, index: $index)
                    Text("\(min(index, cards.count - 1) + 1) of \(cards.count) · swipe up / down")
                        .font(.footnote).foregroundStyle(pal.sub).frame(maxWidth: .infinity)
                    CardBox {
                        Text("Performance").font(.title3.weight(.semibold)).foregroundStyle(pal.text)
                        Text(current.title).font(.subheadline).foregroundStyle(pal.sub)
                        RangeChart(series: store.valueHistory(current.assets, key: current.id), color: pal.accent)
                    }
                    MoversCard(assets: store.visible(nil).filter { $0.held && !$0.manual })
                }
            }
            .pageStyle()
        }
        .refreshable { await store.refresh() }
        .onChange(of: store.rev) { _ in if index >= store.summaries.count { index = 0 } }
    }
}

struct ProfileMenu: View {
    @Environment(\.pal) var pal
    @EnvironmentObject var store: Store
    var body: some View {
        Menu {
            Button("Everyone" + (store.mixed ? " · " + Fmt.symbol(store.ccyOf("Me")).trimmingCharacters(in: .whitespaces) : "")) { store.ownerFilter = nil }
            if store.mixed {
                ForEach(store.currencies.dropFirst(), id: \.self) { c in
                    Button("Everyone · " + Fmt.symbol(c).trimmingCharacters(in: .whitespaces)) { store.ownerFilter = "@" + c }
                }
            }
            Divider()
            ForEach(store.owners, id: \.self) { o in
                Button(o) { store.ownerFilter = o }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.2.fill")
                Text(store.filterLabel).fontWeight(.semibold)
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }
            .font(.subheadline)
            .foregroundStyle(pal.text)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .overlay(Capsule().stroke(pal.outline, lineWidth: 1.2))
        }
    }
}

struct EmptyDashboard: View {
    @Environment(\.pal) var pal
    @Binding var showAdd: Bool
    var body: some View {
        CardBox {
            Text("Let's add your investments").font(.title3.weight(.semibold)).foregroundStyle(pal.text)
            Text("Add stocks, mutual funds, SBI Life ULIP funds, deposits and loans — or bring everything over from the Android app with More › Restore backup.")
                .font(.subheadline).foregroundStyle(pal.sub)
            PillButton(title: "Add a holding") { showAdd = true }
        }
    }
}

// MARK: - Card stack

struct CardStackView: View {
    let cards: [Summary]
    @Binding var index: Int
    @State var drag: CGFloat = 0

    var body: some View {
        let cur = min(index, cards.count - 1)
        ZStack(alignment: .top) {
            ForEach(Array(cards.indices.reversed()), id: \.self) { i in
                let depth = i - cur
                if depth >= 0 && depth <= 2 {
                    SummaryCard(card: cards[i], position: i, count: cards.count)
                        .scaleEffect(depth == 0 ? 1 : 1 - 0.05 * CGFloat(depth), anchor: .bottom)
                        .offset(y: depth == 0 ? min(drag, 40) * 0.6 + min(0, drag) * 0.4 : CGFloat(depth) * 15)
                        .opacity(depth == 0 && drag < 0 ? Double(max(0.35, 1 + drag / 300)) : 1)
                        .zIndex(Double(10 - depth))
                }
            }
        }
        .frame(height: 230 + 30, alignment: .top)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { v in
                    if abs(v.translation.height) > abs(v.translation.width) { drag = v.translation.height }
                }
                .onEnded { v in
                    let t = v.translation.height
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                        if t < -50 && cur < cards.count - 1 { index = cur + 1 } else if t > 50 && cur > 0 { index = cur - 1 }
                        drag = 0
                    }
                }
        )
    }
}

struct SummaryCard: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var store: Store
    let card: Summary
    let position: Int
    let count: Int

    var body: some View {
        let value = card.assets.reduce(0) { $0 + $1.value }
        let today = card.loan ? 0 : card.assets.filter { $0.units > 0 }.reduce(0) { $0 + $1.lastChangeValue }
        let base = value - today
        let todayPct: Double? = base > 0 ? today / base * 100 : nil
        let cv = store.costAndValue(card.assets)
        let gain = cv.value - cv.cost
        let gainPct: Double? = cv.cost > 0 ? gain / cv.cost * 100 : nil
        let spark = Array(store.valueHistory(card.assets, key: card.id).suffix(120).map { $0.1 })
        let holdings = card.assets.filter { $0.held }.count

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(colors: card.gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(card.emoji + "  " + card.title).font(.headline)
                    Spacer()
                    Text(card.loan ? "\(card.assets.count) loans" : "\(holdings) holdings")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.white.opacity(0.2), in: Capsule())
                }
                Text(Fmt.money(value)).font(.system(size: 34, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
                if !card.loan {
                    HStack(spacing: 6) {
                        Image(systemName: today >= 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.caption)
                        Text(Fmt.signed(today) + "   " + Fmt.pct(todayPct) + " today").font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(today >= 0 ? Color(argb: 0xFFB9F6CA) : Color(argb: 0xFFFFCDD2))
                } else {
                    Text("Outstanding").font(.subheadline.weight(.semibold)).opacity(0.85)
                }
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    if !card.loan && cv.cost > 0 {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Invested").font(.caption).opacity(0.8)
                            Text(Fmt.money(cv.cost)).font(.subheadline.weight(.semibold))
                        }
                        Spacer()
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Gain / loss").font(.caption).opacity(0.8)
                            Text(Fmt.money(gain) + "  " + Fmt.pct(gainPct)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    Spacer()
                    if spark.count > 2 {
                        Sparkline(values: spark)
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                            .frame(width: 96, height: 40)
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(22)
            // position dots
            VStack(spacing: 6) {
                ForEach(0..<min(count, 10), id: \.self) { i in
                    Circle().fill(Color.white.opacity(i == position ? 1 : 0.45)).frame(width: i == position ? 9 : 6, height: i == position ? 9 : 6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .padding(.trailing, 10)
        }
        .frame(height: 230)
    }
}

// MARK: - Today's movers

struct Mover: Identifiable {
    let asset: Asset
    let pct: Double
    var id: UUID { asset.id }
}

struct MoversCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @Environment(\.pal) var pal
    let assets: [Asset]
    var body: some View {
        let moved: [Mover] = Array(assets.compactMap { a -> Mover? in
            guard let p = a.lastChangePct else { return nil }
            return Mover(asset: a, pct: p)
        }.sorted { abs($0.pct) > abs($1.pct) }.prefix(5))
        if !moved.isEmpty {
            CardBox {
                Text("Today's movers").font(.title3.weight(.semibold)).foregroundStyle(pal.text)
                ForEach(moved) { m in
                    NavigationLink(value: m.asset.id) {
                        HStack {
                            Text(m.asset.name).foregroundStyle(pal.text).lineLimit(1)
                            Spacer()
                            Text(Fmt.pct(m.pct)).fontWeight(.semibold).foregroundStyle(pal.change(m.pct))
                        }
                        .font(.subheadline)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
